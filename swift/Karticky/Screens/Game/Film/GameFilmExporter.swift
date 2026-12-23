import AVFoundation
import KartickyCore
import SwiftUI

/// Z filmu hry udělá video MP4 (1080 × 1920, 30 snímků za sekundu, bez zvuku) k odeslání.
@MainActor
enum GameFilmExporter {
    static let framesPerSecond = 30
    static let scale: CGFloat = 3

    enum Failure: Error { case video }

    static func export(
        _ film: GameFilm, winnerCard: UIImage?, framesPerSecond: Int = framesPerSecond, progress: (Double) -> Void
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "Karticky-film.mp4")
        try? FileManager.default.removeItem(at: url)
        let width = Int(GameFilmFrame.size.width * scale), height = Int(GameFilmFrame.size.height * scale)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.video }
        writer.startSession(atSourceTime: .zero)

        let script = FilmScript(film)
        let count = Int(script.duration * Double(framesPerSecond))
        // Stojící obraz (popisek, závěr) se nekreslí znovu, jen se zopakuje.
        var drawn: (scene: FilmScript.Scene, buffer: CVPixelBuffer)?
        do {
            for index in 0..<count {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? Failure.video }
                    try await Task.sleep(for: .milliseconds(5))
                }
                let seconds = Double(index) / Double(framesPerSecond)
                let frame = GameFilmFrame(film: film, script: script, seconds: seconds, winnerCard: winnerCard)
                let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(framesPerSecond))
                let scene = script.settledScene(at: seconds)
                let buffer: CVPixelBuffer
                if let drawn, drawn.scene == scene {
                    buffer = drawn.buffer
                } else {
                    buffer = try autoreleasepool { try draw(frame, pool: adaptor.pixelBufferPool) }
                    drawn = (scene, buffer)
                }
                guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? Failure.video }
                progress(Double(index + 1) / Double(count))
                // Obrazovka mezi snímky žije (průběh, Zrušit).
                await Task.yield()
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.video }
        return url
    }

    private static func draw(_ frame: GameFilmFrame, pool: CVPixelBufferPool?) throws -> CVPixelBuffer {
        let renderer = ImageRenderer(content: frame)
        renderer.scale = scale
        renderer.isOpaque = true
        var created: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created) == kCVReturnSuccess, let buffer = created,
              let image = renderer.cgImage else { throw Failure.video }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw Failure.video }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
