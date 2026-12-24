import KartickyUI
import SwiftUI
import UIKit
import XCTest
@testable import KartickyUI

/// Dočasné měření: kolik paměti stojí projet mřížku a seznam karet.
@MainActor
final class CardMemoryMeasure: XCTestCase {
    private func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    private func urls(_ name: String, _ count: Int) throws -> [URL] {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "cards")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return try (0..<count).map { index in
            let url = URL(string: "https://mereni.example/\(name)/\(index).jpg")!
            let data = UIGraphicsImageRenderer(size: CGSize(width: 488, height: 680), format: format).image { context in
                UIColor(hue: CGFloat(index) / CGFloat(count), saturation: 0.7, brightness: 0.8, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 488, height: 680))
            }.jpegData(compressionQuality: 0.8)!
            try data.write(to: directory.appending(path: CardImageCache.fileName(for: url)))
            return url
        }
    }

    private func measure(_ name: String, count: Int, rows: Int, _ content: ([URL]) -> some View) async throws {
        let urls = try urls(name, count)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: AnyView(content(urls)))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(1))
        let before = footprint()
        let scroll = try XCTUnwrap(Self.scrollView(in: window))
        var peak = before
        var position: CGFloat = 0
        while position < scroll.contentSize.height - scroll.bounds.height {
            position += scroll.bounds.height * 0.5
            scroll.setContentOffset(CGPoint(x: 0, y: position), animated: false)
            try await Task.sleep(for: .milliseconds(120))
            peak = max(peak, footprint())
        }
        try await Task.sleep(for: .seconds(1))
        let line = String(format: "%@: karet %d, na začátku %.0f MB, nejvíc %.0f MB, po projetí %.0f MB\n", name, count, before, peak, footprint())
        let file = URL(filePath: "/tmp/karticky-memory.txt")
        let old = (try? Data(contentsOf: file)) ?? Data()
        try (old + Data(line.utf8)).write(to: file)
        window.isHidden = true
        window.rootViewController = nil
        // Druhé měření nemá začínat s obrázky z prvního.
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    func testGrid() async throws {
        try await measure("mrizka", count: 400, rows: 3) { urls in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 16) {
                    ForEach(urls, id: \.self) { CardImage(url: $0, name: "Karta") }
                }
            }
        }
    }

    func testList() async throws {
        try await measure("seznam", count: 300, rows: 1) { urls in
            List(urls, id: \.self) { url in
                HStack {
                    CardImage(url: url, name: "Karta").frame(width: 44)
                    Text("Karta")
                }
            }
        }
    }
}
