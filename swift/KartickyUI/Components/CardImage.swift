import CryptoKit
import ImageIO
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

/// Obrázek karty ze Scryfallu s cache na disku a tenkou světlou hranou. Obrázek se nikdy neořezává
/// (řádek s autorem a copyrightem zůstává), jen se zaoblí rohy jako u karty.
/// Bez adresy nebo bez sítě se ukáže placeholder v barvách karty s názvem.
public struct CardImage: View {
    private let url: URL?
    private let name: String
    private let colors: [ManaColor]
    @State private var image: UIImage?
    @State private var failed = false
    /// Jak velký obrázek je potřeba; `nil`, dokud není známá šířka na displeji.
    @State private var size: CardImageSize?
    @Environment(\.displayScale) private var displayScale

    private struct Request: Equatable {
        var url: URL?
        var size: CardImageSize?
    }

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
        // Tenká světlá hrana, ať tmavé karty nesplynou s pozadím.
        .overlay(CardShape().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isImage)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if width > 0 { size = CardImageSize(pixelWidth: width * displayScale) }
        }
        .onAppear {
            if image == nil, let url { image = CardImageCache.shared.cachedImage(for: url) }
        }
        // Mřížka si pamatuje stav i odscrollovaných buněk: obrázek se pustí, ať ho drží jen cache s limitem.
        .onDisappear { image = nil }
        .task(id: Request(url: url, size: size)) { await load() }
    }

    private func load() async {
        guard let url else {
            image = nil
            return
        }
        guard let size else { return }
        failed = false
        // Obrázek z paměti hned (buňka znovu vytvořená při posouvání neblikne placeholderem).
        if let cached = CardImageCache.shared.cachedImage(for: url, atLeast: size) {
            image = cached
            return
        }
        // Než se načte ostřejší, poslouží menší.
        image = CardImageCache.shared.cachedImage(for: url)
        let loaded = await CardImageCache.shared.image(for: url, size: size)
        guard !Task.isCancelled else { return }
        if let loaded { image = loaded }
        failed = image == nil
    }
}

/// Jak velký obrázek karty se drží v paměti (šířka v bodech displeje). Karta v řádku seznamu má na
/// displeji 120 bodů, obrázek ze Scryfallu 488: dekódovaný celý by zabral zhruba desetkrát víc.
public enum CardImageSize: CGFloat, CaseIterable, Sendable {
    case row = 160
    case tile = 256
    case large = 384
    /// Celý obrázek, jak přišel.
    case full = 100_000

    /// Nejmenší velikost, která je na displeji ostrá.
    init(pixelWidth: CGFloat) {
        self = Self.allCases.first { $0.rawValue >= pixelWidth } ?? .full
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
        return colors.map { $0.lifeGradient[1] } + [Color(hex: 0x15171D)]
    }
}

/// Paměť a disk (`Caches/cards/`) pro obrázky karet. Stejná adresa se stahuje jednou.
///
/// Rychlost při posouvání velkou sbírkou:
/// - obrázek se dekóduje mimo hlavní vlákno (ImageIO), takže se mřížka při zobrazení nezasekne;
/// - v paměti je obrázek jen tak velký, jak se ukazuje (`CardImageSize`); na disku je vždy celý;
/// - paměťová cache má limit v bajtech (celý dekódovaný obrázek karty má ~1,3 MB), ne v počtu kusů,
///   a vyprázdní se, když systému dochází paměť nebo aplikace odejde do pozadí;
/// - disková cache má strop; nejstarší soubory se mažou na pozadí.
public actor CardImageCache {
    public static let shared = CardImageCache()
    /// Strop diskové cache. iOS ji umí smazat sám, ale až když dochází místo.
    public static let diskLimit = 400 * 1024 * 1024

    static let memoryLimit = 64 * 1024 * 1024

    private let memory = ImageMemory()
    private struct Loading: Hashable {
        var url: URL
        var size: CardImageSize
    }

    private var running: [Loading: Task<UIImage?, Never>] = [:]
    private let directory: URL
    private let session: URLSession
    private var pruned = false

    public init(directory: URL? = nil, session: URLSession = .shared) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.directory = directory ?? caches.appending(path: "cards", directoryHint: .isDirectory)
        self.session = session
        memory.cache.totalCostLimit = Self.memoryLimit
    }

    /// Obrázek už v paměti (bez čekání): buňka mřížky ho ukáže hned, bez zábleskového placeholderu.
    /// Největší, který tam je, ale ne menší než `smallest`.
    public nonisolated func cachedImage(for url: URL, atLeast smallest: CardImageSize = .row) -> UIImage? {
        for size in CardImageSize.allCases.reversed() where size.rawValue >= smallest.rawValue {
            if let image = memory.cache.object(forKey: Self.key(url, size)) { return image }
        }
        return nil
    }

    public func image(for url: URL, size: CardImageSize = .full) async -> UIImage? {
        if let cached = cachedImage(for: url, atLeast: size) { return cached }
        let loading = Loading(url: url, size: size)
        if let task = running[loading] { return await task.value }
        pruneOnce()
        let file = directory.appending(path: Self.fileName(for: url))
        let session = session
        let directory = directory
        let task = Task<UIImage?, Never>.detached(priority: .userInitiated) {
            if let data = try? Data(contentsOf: file), let image = Self.decode(data, size: size) { return image }
            var request = URLRequest(url: url)
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = Self.decode(data, size: size) else { return nil }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image
        }
        running[loading] = task
        let image = await task.value
        running[loading] = nil
        if let image { memory.cache.setObject(image, forKey: Self.key(url, size), cost: Self.cost(of: image)) }
        return image
    }

    private static func key(_ url: URL, _ size: CardImageSize) -> NSString {
        "\(Int(size.rawValue)) \(url.absoluteString)" as NSString
    }

    /// Dekódování hned teď (mimo hlavní vlákno). `UIImage(data:)` by dekódoval až při prvním
    /// vykreslení, tedy na hlavním vlákně uprostřed posouvání. Menší velikost se dekóduje rovnou
    /// zmenšená, celý obrázek se v paměti neobjeví.
    static func decode(_ data: Data, size: CardImageSize = .full) -> UIImage? {
        if let small = downsampled(data, to: size) { return small }
        guard let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    /// `nil`, když je obrázek menší než `size` (nebo to obrázek není).
    private static func downsampled(_ data: Data, to size: CardImageSize) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat, width > size.rawValue else { return nil }
        let longer = (max(width, height) * size.rawValue / width).rounded(.up)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longer
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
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
    let cache = NSCache<NSString, UIImage>()
    private var observers: [NSObjectProtocol] = []

    init() {
        // Obrázky na displeji drží jejich buňky dál; ostatní se příště načtou z disku.
        let names = [UIApplication.didReceiveMemoryWarningNotification, UIApplication.didEnterBackgroundNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [cache] _ in cache.removeAllObjects() }
        }
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }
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
