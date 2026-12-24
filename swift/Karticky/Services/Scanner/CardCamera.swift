import AVFoundation
import CoreImage
import KartickyCore
import SwiftUI
import UIKit
import Vision

/// Živá kamera přes celou obrazovku (převzato z `modules/card-scanner/ios/CardLiveScannerView`):
/// několikrát za vteřinu najde v záběru kartu, srovná ji, pozná ilustraci a přečte jméno, typ a řádek
/// s číslem (`CardImageReader`). Fotit se nic nemusí.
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
        let reader = reader
        Task.detached(priority: .userInitiated) { reader.setIndex(await ArtIndexStore.shared.load()) }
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
        // V testech kamera není; odpověď „nepovoleno“ by podle načasování změnila snímky obrazovek.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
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

    /// Snímky a jejich čtení (OCR trvá stovky ms, fronta je skoro pořád obsazená, proto se dočasné
    /// obrázky uvolňují po každém snímku).
    private let queue = DispatchQueue(label: "karticky.camera", autoreleaseFrequency: .workItem)
    /// Spuštění kamery a svítilna zvlášť, ať ťuknutí na svítilnu nečeká za čtením snímků.
    private let sessionQueue = DispatchQueue(label: "karticky.camera.session")
    /// Co chce uživatel: svítilna se zapne, jakmile kamera běží, i když ťukl dřív.
    private var wantsTorch = false
    /// Svítilnu nejde zapnout (zařízení ji nemá, je přehřáté, kamera neběží).
    var onTorchUnavailable: (@Sendable () -> Void)?
    /// Každý snímek je jiný, mezivýsledky se nemají kde znovu použít.
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private var configured = false
    private var lastFrame = Date.distantPast
    private var device: AVCaptureDevice?
    /// Index ilustrací; než se načte (nebo když není), čte se jen text.
    private var index: ArtIndex?

    /// Nejkratší odstup čtených snímků, ať telefon zbytečně nehřeje.
    private let interval: TimeInterval = 0.15

    func setIndex(_ index: ArtIndex?) {
        queue.async { self.index = index }
    }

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
        // Řádek s číslem má na kartě výšku asi 1 mm: ve Full HD je to 8 bodů, ve 4K dvakrát tolik.
        session.sessionPreset = session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            // Karta je kousek od objektivu: ostřit hlavně na blízko.
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            device.videoZoomFactor = Self.zoom(for: device)
            device.unlockForConfiguration()
        }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            // Snímky na výšku, karta stojí jako na displeji.
            connection.videoRotationAngle = 90
        }
        session.commitConfiguration()
    }

    /// Přiblížení, při kterém karta vyplní rámeček na nejkratší vzdálenost, na kterou objektiv zaostří.
    /// Novější telefony ostří až od 20–24 cm; bez přiblížení člověk kartu přisune blíž a text je rozmazaný.
    private static func zoom(for device: AVCaptureDevice) -> CGFloat {
        let minimum = Double(device.minimumFocusDistance) // mm, neznámá = −1
        let view = Double(device.activeFormat.videoFieldOfView) * .pi / 180
        guard minimum > 0, view > 0 else { return 1 }
        // Karta (88 mm) má zabrat asi 45 % delší strany snímku.
        let distance = 88 / 0.45 / (2 * tan(view / 2))
        return min(CGFloat(max(1, minimum / distance)), 2.5, device.maxAvailableVideoZoomFactor)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard Date().timeIntervalSince(lastFrame) >= interval, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = Date()

        let frame = CIImage(cvPixelBuffer: pixelBuffer)
        if let card = CardImageReader.findCard(in: frame).flatMap({ CardImageReader.straighten(frame, $0, context: ciContext) }) {
            onFrame?(CardImageReader.read(card, index: index, context: ciContext))
        } else {
            // Bez obdélníku (karta v obalu, odlesk): přečte se střed záběru, kde je rámeček.
            let region = CGRect(x: 0.15, y: 0.2, width: 0.7, height: 0.6)
            // Čte se rovnou ze snímku kamery; kopie 4K snímku by měla 33 MB.
            onFrame?(CameraFrame(lines: CardImageReader.readLines(pixelBuffer, region: region), cardFound: false))
        }
    }
}
