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
    /// iPad: systém kameru vypnul, protože je na displeji víc aplikací (`true`), nebo ji vrátil.
    var onBlocked: @MainActor (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> CardCameraView {
        let view = CardCameraView()
        view.onFrame = onFrame
        view.onDenied = onDenied
        view.onTorchUnavailable = onTorchUnavailable
        view.onBlocked = onBlocked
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
    /// Natočení obrazu kamery. Telefon je vždy na výšku, iPad se otáčí.
    private var rotation: CGFloat = 90
    var onBlocked: (@MainActor (Bool) -> Void)?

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
        reader.onConfigured = { [weak self] in
            Task { @MainActor in self?.updateRotation(force: true) }
        }
        observeSession()
        let reader = reader
        Task.detached(priority: .userInitiated) { reader.setIndex(await ArtIndexStore.shared.load()) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
        updateRotation()
    }

    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(deviceTurned), name: UIDevice.orientationDidChangeNotification, object: nil
        )
        center.addObserver(
            self, selector: #selector(interrupted), name: AVCaptureSession.wasInterruptedNotification, object: reader.session
        )
        center.addObserver(
            self, selector: #selector(interruptionEnded), name: AVCaptureSession.interruptionEndedNotification, object: reader.session
        )
    }

    /// Otočení o 180° nezmění velikost, `layoutSubviews` se proto nezavolá. Rozhraní se otáčí o chvíli později.
    @objc private func deviceTurned() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.updateRotation()
        }
    }

    // Oznámení kamery nechodí na hlavním vlákně.
    @objc private nonisolated func interrupted(_ notification: Notification) {
        let reason = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
        guard reason == AVCaptureSession.InterruptionReason.videoDeviceNotAvailableWithMultipleForegroundApps.rawValue else { return }
        Task { @MainActor [weak self] in self?.onBlocked?(true) }
    }

    @objc private nonisolated func interruptionEnded(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.onBlocked?(false) }
    }

    /// Na iPadu natočí náhled i čtené snímky podle rozhraní, ať karta stojí tak, jak ji člověk vidí.
    private func updateRotation(force: Bool = false) {
        guard traitCollection.userInterfaceIdiom == .pad,
              let orientation = window?.windowScene?.effectiveGeometry.interfaceOrientation else { return }
        let angle: CGFloat = switch orientation {
        case .landscapeRight: 0
        case .landscapeLeft: 180
        case .portraitUpsideDown: 270
        default: 90
        }
        guard force || angle != rotation else { return }
        rotation = angle
        if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        reader.setRotation(angle)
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
    /// Natočení čtených snímků (90 = na výšku); mění se jen na iPadu.
    private var rotation: CGFloat = 90
    /// Kamera je připojená k náhledu, jde nastavit jeho natočení.
    var onConfigured: (@Sendable () -> Void)?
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

    func setRotation(_ angle: CGFloat) {
        sessionQueue.async {
            self.rotation = angle
            self.applyRotation()
        }
    }

    /// Snímky stojí jako na displeji, karta v nich tedy taky.
    private func applyRotation() {
        for output in session.outputs {
            guard let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(rotation) else { continue }
            connection.videoRotationAngle = rotation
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
        applyRotation()
        // iPad: kamera běží i vedle jiné aplikace, kde to systém dovolí.
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        session.commitConfiguration()
        onConfigured?()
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
