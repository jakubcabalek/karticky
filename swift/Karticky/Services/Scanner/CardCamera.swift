import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import Vision

/// Co kamera přečetla z jednoho snímku: řádky textu karty shora dolů. Prázdné = karta v záběru není.
struct CameraFrame: Sendable {
    var lines: [String]
    /// Karta byla nalezena jako obdélník (jinak se četl střed záběru).
    var cardFound: Bool
}

/// Živá kamera přes celou obrazovku (převzato z `modules/card-scanner/ios/CardLiveScannerView`):
/// několikrát za vteřinu najde v záběru obdélník karty, srovná ho a přečte text ve všech
/// latinkových jazycích karet (it, de, fr, es, pt, en). Fotit se nic nemusí.
struct CardCamera: UIViewRepresentable {
    var isActive: Bool
    var torch: Bool
    var onFrame: @MainActor (CameraFrame) -> Void
    var onDenied: @MainActor () -> Void
    var onTorchUnavailable: @MainActor () -> Void = {}

    func makeUIView(context: Context) -> CardCameraView {
        let view = CardCameraView()
        view.onFrame = onFrame
        view.onDenied = onDenied
        view.onTorchUnavailable = onTorchUnavailable
        return view
    }

    func updateUIView(_ view: CardCameraView, context: Context) {
        view.onFrame = onFrame
        view.onDenied = onDenied
        view.setActive(isActive)
        view.setTorch(torch)
    }

    static func dismantleUIView(_ view: CardCameraView, coordinator: ()) {
        view.setActive(false)
    }
}

final class CardCameraView: UIView {
    var onFrame: (@MainActor (CameraFrame) -> Void)?
    var onDenied: (@MainActor () -> Void)?

    private let previewLayer = AVCaptureVideoPreviewLayer()
    private let reader = CameraReader()
    private var isActive = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .black
        previewLayer.session = reader.session
        previewLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(previewLayer)
        reader.onFrame = { [weak self] frame in
            Task { @MainActor in self?.onFrame?(frame) }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        guard active else {
            reader.stop()
            return
        }
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                if granted, self.isActive {
                    self.reader.start()
                } else if !granted {
                    self.onDenied?()
                }
            }
        }
    }

    func setTorch(_ on: Bool) {
        reader.setTorch(on)
    }

    var onTorchUnavailable: (@MainActor () -> Void)? {
        didSet {
            reader.onTorchUnavailable = { [weak self] in
                Task { @MainActor in self?.onTorchUnavailable?() }
            }
        }
    }
}

/// Kamera a čtení snímků na vlastní frontě (mimo hlavní vlákno).
private final class CameraReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    var onFrame: (@Sendable (CameraFrame) -> Void)?

    /// Snímky a jejich čtení (OCR trvá stovky ms, fronta je skoro pořád obsazená).
    private let queue = DispatchQueue(label: "karticky.camera")
    /// Spuštění kamery a svítilna zvlášť, ať ťuknutí na svítilnu nečeká za čtením snímků.
    private let sessionQueue = DispatchQueue(label: "karticky.camera.session")
    /// Co chce uživatel: svítilna se zapne, jakmile kamera běží, i když ťukl dřív.
    private var wantsTorch = false
    /// Svítilnu nejde zapnout (zařízení ji nemá, je přehřáté, kamera neběží).
    var onTorchUnavailable: (@Sendable () -> Void)?
    private let ciContext = CIContext()
    private var configured = false
    private var busy = false
    private var lastFrame = Date.distantPast
    private var device: AVCaptureDevice?

    /// Snímků za vteřinu, které se čtou (OCR je pomalé, víc nepomůže).
    private let interval: TimeInterval = 0.25

    func start() {
        sessionQueue.async {
            self.configureIfNeeded()
            if !self.session.isRunning { self.session.startRunning() }
            // Spuštění kamery svítilnu zhasne; zapne se znovu, pokud ji uživatel chce.
            self.applyTorch()
        }
    }

    func stop() {
        sessionQueue.async {
            self.setTorchHardware(false)
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func setTorch(_ on: Bool) {
        sessionQueue.async {
            guard on != self.wantsTorch else { return }
            self.wantsTorch = on
            self.applyTorch()
        }
    }

    private func applyTorch() {
        guard session.isRunning else { return }
        if !setTorchHardware(wantsTorch), wantsTorch { onTorchUnavailable?() }
    }

    /// Zapne nebo zhasne svítilnu; `false`, když to nejde.
    @discardableResult
    private func setTorchHardware(_ on: Bool) -> Bool {
        guard let device, device.hasTorch, device.isTorchModeSupported(on ? .on : .off) else { return !on }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if on {
                guard device.isTorchAvailable else { return false }
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            return true
        } catch {
            return false
        }
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else {
            session.commitConfiguration()
            return
        }
        self.device = device
        session.addInput(input)
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            // Karta je kousek od objektivu: ostřit hlavně na blízko.
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            device.unlockForConfiguration()
        }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            // Snímky na výšku, karta stojí jako na displeji.
            connection.videoRotationAngle = 90
        }
        session.commitConfiguration()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !busy, Date().timeIntervalSince(lastFrame) >= interval,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        busy = true
        lastFrame = Date()
        defer { busy = false }

        let frame = CIImage(cvPixelBuffer: pixelBuffer)
        if let card = straightenedCard(frame) {
            onFrame?(CameraFrame(lines: Self.readLines(card, region: nil), cardFound: true))
        } else {
            // Bez obdélníku (karta v obalu, odlesk): přečte se střed záběru, kde je rámeček.
            let region = CGRect(x: 0.15, y: 0.2, width: 0.7, height: 0.6)
            guard let image = ciContext.createCGImage(frame, from: frame.extent) else { return }
            onFrame?(CameraFrame(lines: Self.readLines(image, region: region), cardFound: false))
        }
    }

    private func straightenedCard(_ frame: CIImage) -> CGImage? {
        let rectangles = VNDetectRectanglesRequest()
        rectangles.minimumAspectRatio = 0.6 // karta 63 × 88 mm ≈ 0,72
        rectangles.maximumAspectRatio = 0.85
        rectangles.minimumSize = 0.3
        rectangles.minimumConfidence = 0.6
        rectangles.quadratureTolerance = 25
        rectangles.maximumObservations = 1
        try? VNImageRequestHandler(ciImage: frame, options: [:]).perform([rectangles])
        guard let card = rectangles.results?.first else { return nil }
        let size = frame.extent.size
        let corner = { (point: CGPoint) in CIVector(x: point.x * size.width, y: point.y * size.height) }
        var straightened = frame.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": corner(card.topLeft),
            "inputTopRight": corner(card.topRight),
            "inputBottomLeft": corner(card.bottomLeft),
            "inputBottomRight": corner(card.bottomRight)
        ])
        if straightened.extent.width > straightened.extent.height { straightened = straightened.oriented(.right) }
        return ciContext.createCGImage(straightened, from: straightened.extent)
    }

    /// Text karty po řádcích shora dolů. Bez opravy slov: jména karet nejsou ve slovníku.
    private static func readLines(_ image: CGImage, region: CGRect?) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["it-IT", "de-DE", "fr-FR", "es-ES", "pt-BR", "en-US"]
        request.minimumTextHeight = 0.015
        if let region { request.regionOfInterest = region }
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let observations = (request.results ?? []).filter { ($0.topCandidates(1).first?.confidence ?? 0) > 0.3 }
        // Vision má počátek vlevo dole: shora dolů = od největšího y.
        return observations
            .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            .compactMap { $0.topCandidates(1).first?.string }
    }
}
