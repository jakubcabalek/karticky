import CryptoKit
import SwiftUI
import UIKit

/// Tvar karty: poměr 63 × 88 mm a zaoblení jako skutečná karta (podle šířky).
public struct CardShape: InsettableShape {
    public static let aspectRatio: CGFloat = 63.0 / 88.0
    private var insetAmount: CGFloat = 0

    public init() {}

    public func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.048
        let inner = rect.insetBy(dx: insetAmount, dy: insetAmount)
        return Path(roundedRect: inner, cornerRadius: max(0, radius - insetAmount), style: .continuous)
    }

    public func inset(by amount: CGFloat) -> CardShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }
}

/// Obrázek karty ze Scryfallu s cache na disku a tenkým zlatým okrajem. Obrázek se nikdy neořezává
/// (řádek s autorem a copyrightem zůstává), jen se zaoblí rohy jako u karty.
/// Bez adresy nebo bez sítě se ukáže placeholder v barvách karty s názvem.
public struct CardImage: View {
    private let url: URL?
    private let name: String
    private let colors: [ManaColor]
    @State private var image: UIImage?
    @State private var failed = false

    public init(url: URL?, name: String, colors: [ManaColor] = []) {
        self.url = url
        self.name = name
        self.colors = colors
        // Obrázek, který už je v paměti, se ukáže hned při prvním vykreslení (žádné bliknutí).
        _image = State(initialValue: url.flatMap { CardImageCache.shared.cachedImage(for: $0) })
    }

    public init(_ card: CardSummary) {
        self.init(url: card.imageURL, name: card.name, colors: card.colors)
    }

    public var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                CardPlaceholder(name: name, colors: colors, isLoading: url != nil && !failed)
            }
        }
        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        .clipShape(CardShape())
        // Tenký zlatý okraj jako v návrhu (box-shadow 0 0 0 1px rgba(217,166,83,0.45)).
        .overlay(CardShape().strokeBorder(Color(hex: 0xD9A653, opacity: 0.45), lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isImage)
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            failed = false
            // Obrázek z paměti hned (buňka znovu vytvořená při posouvání neblikne placeholderem).
            if let cached = CardImageCache.shared.cachedImage(for: url) {
                image = cached
                return
            }
            image = nil
            image = await CardImageCache.shared.image(for: url)
            failed = image == nil
        }
    }
}

/// Náhradní obrázek: přechod barev karty, název a jemný rámeček (žádná kopie rámu Magicu).
struct CardPlaceholder: View {
    let name: String
    let colors: [ManaColor]
    let isLoading: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack {
                LinearGradient(
                    colors: ManaColor.placeholderStops(colors), startPoint: .topLeading, endPoint: .bottomTrailing
                )
                CardShape()
                    .inset(by: width * 0.045)
                    .strokeBorder(.white.opacity(0.35), lineWidth: max(1, width * 0.008))
                VStack(spacing: width * 0.04) {
                    Text(name)
                        .font(.system(size: max(9, width * 0.085), weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                    if isLoading {
                        ProgressView().tint(.white).controlSize(width > 160 ? .regular : .mini)
                    }
                }
                .padding(width * 0.1)
            }
        }
    }
}

extension ManaColor {
    static func placeholderStops(_ colors: [ManaColor]) -> [Color] {
        let gradient = (colors.first ?? .colorless).lifeGradient
        guard colors.count > 1 else { return [gradient[0], gradient[1], gradient[2]] }
        return colors.map { $0.lifeGradient[1] } + [Color(hex: 0x1A1714)]
    }
}

/// Paměť a disk (`Caches/cards/`) pro obrázky karet. Stejná adresa se stahuje jednou.
///
/// Rychlost při posouvání velkou sbírkou:
/// - obrázek se dekóduje mimo hlavní vlákno (ImageIO), takže se mřížka při zobrazení nezasekne;
/// - paměťová cache má limit v bajtech (dekódovaný obrázek karty má ~1,3 MB), ne v počtu kusů;
/// - disková cache má strop; nejstarší soubory se mažou na pozadí.
public actor CardImageCache {
    public static let shared = CardImageCache()
    /// Strop diskové cache. iOS ji umí smazat sám, ale až když dochází místo.
    public static let diskLimit = 400 * 1024 * 1024

    private let memory = ImageMemory()
    private var running: [URL: Task<UIImage?, Never>] = [:]
    private let directory: URL
    private let session: URLSession
    private var pruned = false

    public init(directory: URL? = nil, session: URLSession = .shared) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.directory = directory ?? caches.appending(path: "cards", directoryHint: .isDirectory)
        self.session = session
        memory.cache.totalCostLimit = 120 * 1024 * 1024
    }

    /// Obrázek už v paměti (bez čekání): buňka mřížky ho ukáže hned, bez zábleskového placeholderu.
    public nonisolated func cachedImage(for url: URL) -> UIImage? {
        memory.cache.object(forKey: url as NSURL)
    }

    public func image(for url: URL) async -> UIImage? {
        if let cached = memory.cache.object(forKey: url as NSURL) { return cached }
        if let task = running[url] { return await task.value }
        pruneOnce()
        let file = directory.appending(path: Self.fileName(for: url))
        let session = session
        let directory = directory
        let task = Task<UIImage?, Never>.detached(priority: .userInitiated) {
            if let data = try? Data(contentsOf: file), let image = Self.decode(data) { return image }
            var request = URLRequest(url: url)
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = Self.decode(data) else { return nil }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image
        }
        running[url] = task
        let image = await task.value
        running[url] = nil
        if let image { memory.cache.setObject(image, forKey: url as NSURL, cost: Self.cost(of: image)) }
        return image
    }

    /// Dekódování hned teď (mimo hlavní vlákno). `UIImage(data:)` by dekódoval až při prvním
    /// vykreslení, tedy na hlavním vlákně uprostřed posouvání.
    static func decode(_ data: Data) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    static func cost(of image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return max(1, cgImage.bytesPerRow * cgImage.height)
    }

    private func pruneOnce() {
        guard !pruned else { return }
        pruned = true
        let directory = directory
        Task.detached(priority: .background) {
            Self.prune(directory: directory, limit: Self.diskLimit)
        }
    }

    private struct CachedFile {
        let url: URL
        let date: Date
        let size: Int
    }

    /// Smaže nejstarší soubory, dokud cache nebude pod limitem. Vrátí počet smazaných.
    @discardableResult
    static func prune(directory: URL, limit: Int) -> Int {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: .skipsHiddenFiles
        ) else { return 0 }
        var entries = files.compactMap { file -> CachedFile? in
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            let size = values.totalFileAllocatedSize ?? values.fileSize ?? 0
            return CachedFile(url: file, date: values.contentModificationDate ?? .distantPast, size: size)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > limit else { return 0 }
        entries.sort { $0.date < $1.date }
        var removed = 0
        for entry in entries where total > limit {
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                total -= entry.size
                removed += 1
            }
        }
        return removed
    }

    static func fileName(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        return digest.map { String(format: "%02x", $0) }.joined() + "." + ext
    }

    /// Scryfall chce rozpoznatelný User-Agent (docs/swiftui-plan.md, bod 3).
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "Karticky/\(version)"
    }
}

/// NSCache je bezpečná z více vláken (dokumentace Foundation); obal ji tak označí pro Swift 6.
private final class ImageMemory: @unchecked Sendable {
    let cache = NSCache<NSURL, UIImage>()
}

#if DEBUG
#Preview("CardImage") {
    ScrollView(.horizontal) {
        HStack(spacing: 12) {
            ForEach(CardSummary.samples.prefix(4)) { card in
                CardImage(card).frame(width: 140)
            }
        }
        .padding()
    }
}
#endif
