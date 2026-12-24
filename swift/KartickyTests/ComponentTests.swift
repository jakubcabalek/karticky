import Foundation
import Testing
import UIKit
@testable import Karticky
@testable import KartickyUI

@Test func manaSymbolsParseScryfallCost() {
    #expect(ManaSymbol.parse("{2}{U}{U}") == [.generic("2"), .color(.blue), .color(.blue)])
    #expect(ManaSymbol.parse("{W/U}{G/P}{X}{C}") == [.hybrid(.white, .blue), .color(.green), .generic("X"), .generic("◇")])
    #expect(ManaSymbol.parse("{2/W}{S}") == [.generic("2/W"), .generic("S")])
    #expect(ManaSymbol.parse("").isEmpty)
    #expect(ManaSymbol.parse("{R} // {1}{U}") == [.color(.red), .generic("1"), .color(.blue)])
}

@Test func cardImageCacheFileNameIsStable() throws {
    let url = try #require(URL(string: "https://cards.scryfall.io/normal/front/a/b/ab.jpg?1700000000"))
    let other = try #require(URL(string: "https://cards.scryfall.io/normal/front/a/b/ab.jpg?2"))
    let name = CardImageCache.fileName(for: url)
    #expect(name == CardImageCache.fileName(for: url))
    #expect(name.hasSuffix(".jpg"))
    #expect(name.count == 64 + 4)
    #expect(name != CardImageCache.fileName(for: other))
}

@Test func cardShapeKeepsCardRatio() {
    #expect(abs(CardShape.aspectRatio - 63.0 / 88.0) < 0.0001)
}

@Test func imageCachePrunesOldestFilesOverLimit() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let chunk = Data(repeating: 7, count: 64 * 1024)
    for index in 0..<10 {
        let file = directory.appending(path: "\(index).jpg")
        try chunk.write(to: file)
        let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 60)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path(percentEncoded: false))
    }
    // Pod limitem se nic nemaže.
    #expect(CardImageCache.prune(directory: directory, limit: 100 * 1024 * 1024) == 0)
    // Nad limitem zmizí nejstarší soubory, nejnovější zůstanou.
    let removed = CardImageCache.prune(directory: directory, limit: 5 * 64 * 1024 + 1024)
    #expect(removed >= 5)
    let left = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
    #expect(left.contains("9.jpg"))
    #expect(!left.contains("0.jpg"))
}

@Test func decodedImageCostsItsBitmapSize() throws {
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 56), format: {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return format
    }())
    let png = try #require(renderer.image { context in
        UIColor.orange.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 56))
    }.pngData())
    let image = try #require(CardImageCache.decode(png))
    #expect(image.size == CGSize(width: 40, height: 56))
    #expect(CardImageCache.cost(of: image) >= 40 * 56 * 4)
    #expect(CardImageCache.decode(Data("není obrázek".utf8)) == nil)
}

private func cardPicture() throws -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 488, height: 680), format: format)
    return try #require(renderer.image { context in
        UIColor.orange.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 488, height: 680))
    }.jpegData(compressionQuality: 0.9))
}

@Test func smallCardIsDecodedSmall() throws {
    let data = try cardPicture()
    let row = try #require(CardImageCache.decode(data, size: .row))
    #expect(row.size.width == 160)
    #expect(abs(row.size.height - 223) <= 1)
    #expect(try #require(CardImageCache.decode(data, size: .full)).size == CGSize(width: 488, height: 680))
    #expect(CardImageCache.cost(of: row) * 8 < 488 * 680 * 4)
    #expect(CardImageCache.decode(Data("není obrázek".utf8), size: .row) == nil)
}

@Test func imageSizeCoversPixelsOnScreen() {
    #expect(CardImageSize(pixelWidth: 120) == .row)
    #expect(CardImageSize(pixelWidth: 160) == .row)
    #expect(CardImageSize(pixelWidth: 161) == .tile)
    #expect(CardImageSize(pixelWidth: 345) == .large)
    #expect(CardImageSize(pixelWidth: 510) == .full)
}

@Test func cachedImageIsNeverSmallerThanWanted() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = try #require(URL(string: "https://cards.example/normal/karta.jpg"))
    try cardPicture().write(to: directory.appending(path: CardImageCache.fileName(for: url)))
    let cache = CardImageCache(directory: directory)
    #expect(await cache.image(for: url, size: .row)?.size.width == 160)
    #expect(cache.cachedImage(for: url)?.size.width == 160)
    #expect(cache.cachedImage(for: url, atLeast: .large) == nil)
    #expect(await cache.image(for: url)?.size.width == 488)
    // Větší už v paměti je, menší se znovu nedekóduje.
    #expect(await cache.image(for: url, size: .tile)?.size.width == 488)
}

@Test func inflatedFileFollowsItsSource() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let packed = directory.appending(path: "data-v1.deflate")
    #expect(InflatedFile.read(packed) == nil)
    func write(_ text: String, _ time: TimeInterval) throws {
        try ((Data(text.utf8) as NSData).compressed(using: .zlib) as Data).write(to: packed)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(time)], ofItemAtPath: packed.path(percentEncoded: false)
        )
    }
    try write("první", -60)
    #expect(InflatedFile.read(packed) == Data("první".utf8))
    #expect(InflatedFile.read(packed) == Data("první".utf8))
    try write("druhý", 60)
    #expect(InflatedFile.read(packed) == Data("druhý".utf8))
}
