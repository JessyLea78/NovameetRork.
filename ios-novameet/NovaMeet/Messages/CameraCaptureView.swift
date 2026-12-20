import SwiftUI
import AVFoundation
import CoreImage
import PhotosUI
import UniformTypeIdentifiers
import UIKit

enum CaptureMode: String, Identifiable, CaseIterable {
    case photo, video
    var id: String { rawValue }
    var title: String { self == .photo ? "Photo" : "Vidéo" }
}

/// Filters live camera frames off the main thread: reduce, apply the look, render a CGImage.
nonisolated final class FrameProcessor: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "nova.camera.frames", qos: .userInitiated)
    private let lock = NSLock()
    private var look = FilterLook()
    private let tracker = FaceTracker()
    private var lastFrame: CFTimeInterval = 0
    /// Called with the filtered frame (nil when the look is neutral, so the raw preview shows) and the face count.
    var onFrame: (@Sendable (CGImage?, Int) -> Void)?

    func setLook(_ l: FilterLook) {
        lock.lock(); look = l; lock.unlock()
        if !l.needsFaces { tracker.reset() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.lock(); let current = look; lock.unlock()
        guard !current.isIdentity else {
            if lastFrame != 0 { lastFrame = 0; onFrame?(nil, 0) }
            return
        }
        // ~30 fps cap keeps the GPU and battery calm.
        let now = CACurrentMediaTime()
        guard now - lastFrame >= 1.0 / 30 else { return }
        lastFrame = now
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: buffer)
        let side = max(image.extent.width, image.extent.height)
        if side > 960 {
            let s = 960 / side
            image = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let faces = current.needsFaces ? tracker.faces(for: image, every: 2, maxSide: 480) : []
        let out = NovaImaging.apply(current, to: image, faces: faces)
        let cg = NovaImaging.context.createCGImage(out, from: image.extent)
        onFrame?(cg, faces.count)
    }
}

/// Owns the AVCaptureSession on its own serial queue. All delegate callbacks are hopped back to the main actor.
nonisolated final class CameraEngine: NSObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    let processor = FrameProcessor()
    private let queue = DispatchQueue(label: "nova.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let dataOutput = AVCaptureVideoDataOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var configured = false
    /// 4K sans filtre : demandé par l'utilisateur, appliqué seulement si l'appareil le permet.
    nonisolated(unsafe) var wants4K = false

    var is4KActive: Bool { session.sessionPreset == .hd4K3840x2160 }

    private var photoHandler: (@Sendable (Result<UIImage, Error>) -> Void)?
    private var movieHandler: (@Sendable (Result<URL, Error>) -> Void)?

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            // Multi-lens virtual cameras first: iOS switches between ultra-wide, wide and telephoto as you zoom.
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera, .external],
            mediaType: .video, position: .unspecified
        ).devices
    }

    /// Returns the device in use, or nil when no camera exists.
    func configure(preferFront: Bool, withAudio: Bool, maxDuration: Double, completion: @escaping @Sendable (AVCaptureDevice?) -> Void) {
        queue.async { [self] in
            let all = Self.devices()
            let wanted: AVCaptureDevice.Position = preferFront ? .front : .back
            guard let device = all.first(where: { $0.position == wanted }) ?? all.first,
                  let input = try? AVCaptureDeviceInput(device: device) else {
                completion(nil); return
            }
            session.beginConfiguration()
            if wants4K, session.canSetSessionPreset(.hd4K3840x2160) { session.sessionPreset = .hd4K3840x2160 }
            else if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            if let old = videoInput { session.removeInput(old) }
            if session.canAddInput(input) { session.addInput(input); videoInput = input }
            if withAudio, audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
               let a = try? AVCaptureDeviceInput(device: mic), session.canAddInput(a) {
                session.addInput(a); audioInput = a
            }
            Self.tune(device)
            if !configured {
                if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
                photoOutput.maxPhotoQualityPrioritization = .quality
                if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
                dataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                dataOutput.alwaysDiscardsLateVideoFrames = true
                dataOutput.setSampleBufferDelegate(processor, queue: processor.queue)
                if session.canAddOutput(dataOutput) { session.addOutput(dataOutput) }
                configured = true
            }
            if let best = device.activeFormat.supportedMaxPhotoDimensions.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
                photoOutput.maxPhotoDimensions = best
            }
            if let mc = movieOutput.connection(with: .video), mc.isVideoStabilizationSupported {
                mc.preferredVideoStabilizationMode = .auto
            }
            movieOutput.maxRecordedDuration = CMTime(seconds: maxDuration, preferredTimescale: 600)
            if let c = dataOutput.connection(with: .video) {
                let angle: CGFloat = device.deviceType == .external ? 0 : 90
                if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
                if c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = device.position == .front
                }
            }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
            completion(device)
        }
    }

    func addAudioIfPossible() {
        queue.async { [self] in
            guard audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
                  let a = try? AVCaptureDeviceInput(device: mic) else { return }
            session.beginConfiguration()
            if session.canAddInput(a) { session.addInput(a); audioInput = a }
            session.commitConfiguration()
        }
    }

    func stop() {
        queue.async { [self] in
            setTorchNow(false)
            if movieOutput.isRecording { movieOutput.stopRecording() }
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Continuous autofocus / exposure / white balance, low-light boost, HDR video when the format allows it,
    /// and a 1x starting zoom on multi-lens cameras (which otherwise start on the ultra-wide lens).
    nonisolated static func tune(_ device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isSmoothAutoFocusSupported { device.isSmoothAutoFocusEnabled = true }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
        if device.isLowLightBoostSupported { device.automaticallyEnablesLowLightBoostWhenAvailable = true }
        if device.activeFormat.isVideoHDRSupported { device.automaticallyAdjustsVideoHDREnabled = true }
        if device.isVirtualDevice, device.deviceType != .builtInDualCamera,
           let wide = device.virtualDeviceSwitchOverVideoZoomFactors.first {
            device.videoZoomFactor = CGFloat(truncating: wide)
        }
    }

    /// Base zoom factor that the UI calls "1x".
    nonisolated static func baseZoom(_ device: AVCaptureDevice) -> CGFloat {
        guard device.isVirtualDevice, device.deviceType != .builtInDualCamera,
              let wide = device.virtualDeviceSwitchOverVideoZoomFactors.first else { return 1 }
        return CGFloat(truncating: wide)
    }

    /// Sets the zoom as a multiple of the 1x lens (0.5 = ultra-wide when available), clamped to the device.
    func setZoom(_ relative: CGFloat) {
        queue.async { [self] in
            guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            let base = Self.baseZoom(device)
            let upper = min(device.maxAvailableVideoZoomFactor, base * 10)
            device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(upper, relative * base))
            device.unlockForConfiguration()
        }
    }

    var supportsFlash: Bool { photoOutput.supportedFlashModes.contains(.on) }

    func capturePhoto(angle: CGFloat, mirrored: Bool, flash: Bool, _ handler: @escaping @Sendable (Result<UIImage, Error>) -> Void) {
        queue.async { [self] in
            guard session.isRunning else { handler(.failure(CameraFailure("La caméra n'est pas prête."))); return }
            if let c = photoOutput.connection(with: .video) {
                if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
                if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = mirrored }
            }
            photoHandler = handler
            let settings = AVCapturePhotoSettings()
            settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = photoOutput.maxPhotoQualityPrioritization
            if flash, photoOutput.supportedFlashModes.contains(.on) { settings.flashMode = .on }
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func startRecording(angle: CGFloat, mirrored: Bool, torch: Bool, _ handler: @escaping @Sendable (Result<URL, Error>) -> Void) {
        queue.async { [self] in
            guard session.isRunning, !movieOutput.isRecording else {
                handler(.failure(CameraFailure("La caméra n'est pas prête."))); return
            }
            if let c = movieOutput.connection(with: .video) {
                if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
                if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = mirrored }
            }
            if torch { setTorchNow(true) }
            movieHandler = handler
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("cam-\(UUID().uuidString).mov")
            movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        queue.async { [self] in if movieOutput.isRecording { movieOutput.stopRecording() } }
    }

    private func setTorchNow(_ on: Bool) {
        guard let d = videoInput?.device, d.hasTorch, d.isTorchAvailable else { return }
        do {
            try d.lockForConfiguration()
            d.torchMode = on ? .on : .off
            d.unlockForConfiguration()
        } catch {
            print("[NovaMeet] torch failed: \(error)")
        }
    }

    // MARK: Delegates

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let handler = photoHandler
        photoHandler = nil
        if let error { handler?(.failure(error)); return }
        guard let data = photo.fileDataRepresentation(), let image = UIImage(data: data) else {
            handler?(.failure(CameraFailure("La photo n'a pas pu être enregistrée."))); return
        }
        handler?(.success(image))
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let handler = movieHandler
        movieHandler = nil
        queue.async { [self] in setTorchNow(false) }
        if let error {
            // Reaching the duration limit reports an "error" while the file is complete.
            let finished = (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false
            if !finished { handler?(.failure(error)); return }
        }
        handler?(.success(outputFileURL))
    }
}

nonisolated struct CameraFailure: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@Observable
final class CameraModel {
    enum Status: Equatable { case starting, running, denied, unavailable }

    var status: Status = .starting
    var recording = false
    var recordStart: Date?
    var micDenied = false
    var front = false
    var canFlip = false
    var busy = false
    var errorText: String?
    var flashOn = false
    var hasFlash = false
    var hasTorch = false
    var faceCount = 0
    var look = FilterLook() { didSet { engine.processor.setLook(look) } }
    /// Mode 4K (sans filtre). Les filtres temps réel restent en 1080p : activer l'un désactive l'autre.
    var uhd = false
    var supports4K: Bool { device?.supportsSessionPreset(.hd4K3840x2160) ?? false }

    func toggle4K() async {
        guard !recording else { return }
        uhd.toggle()
        if uhd { look = FilterLook() }
        engine.wants4K = uhd
        Haptics.tap()
        await configure(audio: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        if uhd && !engine.is4KActive { uhd = false; engine.wants4K = false; errorText = "Le 4K n'est pas disponible sur cet appareil." }
    }
    var maxDuration: Double = DMMediaPrep.maxDuration

    let engine = CameraEngine()
    private var device: AVCaptureDevice?
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    weak var previewLayer: AVCaptureVideoPreviewLayer?
    weak var filteredLayer: CALayer?

    init() {
        engine.processor.onFrame = { [weak self] image, faces in
            guard let model = self else { return }
            Task { @MainActor in
                let `self` = model
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.filteredLayer?.contents = image
                self.filteredLayer?.isHidden = image == nil
                CATransaction.commit()
                if self.faceCount != faces { self.faceCount = faces }
            }
        }
    }

    func start(mode: CaptureMode) async {
        // PermissionGate asks the system at first use and reports the real state afterwards.
        _ = await PermissionGate.ensure(mode == .video ? [.camera, .microphone] : [.camera])
        guard await PermissionGate.state(.camera) == .authorized else { status = .denied; return }
        var audio = false
        if mode == .video { audio = await PermissionGate.state(.microphone) == .authorized; micDenied = !audio }
        else { audio = await PermissionGate.state(.microphone) == .authorized }
        guard !CameraEngine.devices().isEmpty else { status = .unavailable; return }
        canFlip = Set(CameraEngine.devices().map(\.position)).count > 1
        await configure(audio: audio)
    }

    private func configure(audio: Bool) async {
        let engine = engine
        let front = front
        let max = maxDuration
        let device: AVCaptureDevice? = await withCheckedContinuation { cont in
            engine.configure(preferFront: front, withAudio: audio, maxDuration: max) { d in cont.resume(returning: d) }
        }
        guard let device else { status = .unavailable; return }
        self.device = device
        zoom = 1; zoomAtGestureStart = 1
        hasTorch = device.hasTorch
        hasFlash = device.hasFlash || device.position == .front
        if let previewLayer {
            coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            if let c = previewLayer.connection, let angle = coordinator?.videoRotationAngleForHorizonLevelPreview,
               c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        }
        engine.processor.setLook(look)
        status = .running
    }

    func modeChanged(_ mode: CaptureMode) async {
        guard mode == .video, status == .running else { return }
        let granted = await PermissionGate.ensure(.microphone)
        micDenied = !granted
        if granted { engine.addAudioIfPossible() }
    }

    func flip() async {
        guard canFlip, !recording else { return }
        front.toggle()
        Haptics.tap()
        await configure(audio: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
    }

    var isFrontCamera: Bool { device?.position == .front }
    var zoom: CGFloat = 1
    private var zoomAtGestureStart: CGFloat = 1
    func zoomChanged(_ magnification: CGFloat) {
        if magnification == 1 { zoomAtGestureStart = zoom }
        let lower: CGFloat = (device.map { $0.minAvailableVideoZoomFactor / CameraEngine.baseZoom($0) }) ?? 1
        zoom = max(lower, min(10, zoomAtGestureStart * magnification))
        engine.setZoom(zoom)
    }
    func zoomEnded() { zoomAtGestureStart = zoom }
    private var captureAngle: CGFloat { coordinator?.videoRotationAngleForHorizonLevelCapture ?? 90 }
    private var mirrored: Bool { device?.position == .front }

    func takePhoto() async -> UIImage? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        Haptics.tap()
        let engine = engine
        let angle = captureAngle
        let mirror = mirrored
        let flash = flashOn && !isFrontCamera
        let result: Result<UIImage, Error> = await withCheckedContinuation { cont in
            engine.capturePhoto(angle: angle, mirrored: mirror, flash: flash) { cont.resume(returning: $0) }
        }
        switch result {
        case .success(let img): return img
        case .failure(let e): errorText = e.localizedDescription; Haptics.error(); return nil
        }
    }

    /// Starts recording; `finished` fires when the clip is written (stop button or duration limit).
    func startRecording(finished: @escaping (URL) -> Void) {
        guard !recording else { return }
        recording = true
        recordStart = Date()
        Haptics.tap()
        let engine = engine
        let angle = captureAngle
        let mirror = mirrored
        let torch = flashOn && hasTorch
        Task {
            let result: Result<URL, Error> = await withCheckedContinuation { cont in
                engine.startRecording(angle: angle, mirrored: mirror, torch: torch) { cont.resume(returning: $0) }
            }
            recording = false
            recordStart = nil
            switch result {
            case .success(let url): finished(url)
            case .failure(let e): errorText = e.localizedDescription; Haptics.error()
            }
        }
    }

    func stopRecording() { engine.stopRecording() }
    func stop() { engine.stop() }

    static func authorize(_ type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: type)
        default: return false
        }
    }
}

/// Live preview: the raw AVCaptureVideoPreviewLayer, with the filtered frames drawn on top when a look is active.
struct CameraPreview: UIViewRepresentable {
    let model: CameraModel

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        let filtered = CALayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            filtered.contentsGravity = .resizeAspectFill
            filtered.masksToBounds = true
            filtered.isHidden = true
            layer.addSublayer(filtered)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            filtered.frame = bounds
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = model.engine.session
        v.previewLayer.videoGravity = .resizeAspectFill
        model.previewLayer = v.previewLayer
        model.filteredLayer = v.filtered
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Look picker shared by the camera and the editor: Beauty / Fun / Artistic / Effects / Favourites,
/// a "No filter" reset, adjustable beauty and filter intensity. Long-press an item to (un)favourite it.
struct LookStrip: View {
    @Binding var look: FilterLook
    @State private var category: LookCategory = .beauty
    @State private var favorites: [LookItem] = LookFavorites.load()

    private var items: [LookItem] { category == .favorites ? favorites : category.items }

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LookCategory.allCases) { c in tabButton(c) }
                }
                .padding(.horizontal, 16)
            }
            sliderRow
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    noneButton
                    if items.isEmpty && category == .favorites {
                        Text("Appui long sur un filtre ou un effet pour l'ajouter ici.")
                            .font(.caption).foregroundStyle(.white.opacity(0.8))
                            .frame(maxWidth: 220, alignment: .leading)
                    }
                    ForEach(items) { item in itemButton(item) }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private var sliderRow: some View {
        if category == .beauty {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Nova.pink)
                Text("Beauté").font(.caption.weight(.bold)).foregroundStyle(.white)
                Slider(value: $look.beauty, in: 0...1)
                    .tint(Nova.pink)
                    .accessibilityLabel("Intensité beauté")
                Text(look.beauty < 0.01 ? "Off" : "\(Int(look.beauty * 100))").font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white).frame(width: 30, alignment: .trailing)
            }
        } else if look.filter != .none && (category == .artistic || category == .effects || category == .favorites) {
            HStack(spacing: 10) {
                Text(look.filter.title).font(.caption.weight(.bold)).foregroundStyle(.white)
                Slider(value: $look.intensity, in: 0.1...1)
                    .tint(Nova.cyan)
                    .accessibilityLabel("Intensité du filtre")
            }
        }
    }

    private var noneButton: some View {
        let active = look.isIdentity
        return Button {
            look = FilterLook(filter: .none, intensity: look.intensity, effect: .none, beauty: 0)
            Haptics.tap()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: "circle.slash").font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().strokeBorder(active ? Nova.cyan : .white.opacity(0.3), lineWidth: active ? 3 : 1))
                Text("Aucun filtre").font(.caption2.weight(.semibold))
                    .foregroundStyle(active ? Nova.cyan : .white)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Aucun filtre")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func isOn(_ item: LookItem) -> Bool {
        switch item {
        case .filter(let f): look.filter == f
        case .effect(let e): look.effect == e
        }
    }

    private func itemButton(_ item: LookItem) -> some View {
        let on = isOn(item)
        let fav = favorites.contains(item)
        let accent: Color = {
            if case .effect = item { return Nova.pink }
            return Nova.cyan
        }()
        return Button {
            switch item {
            case .filter(let f): look.filter = on ? .none : f
            case .effect(let e): look.effect = on ? .none : e
            }
            Haptics.tap()
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    switch item {
                    case .filter(let f):
                        Circle()
                            .fill(LinearGradient(colors: f.swatch.map(Color.init), startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 50, height: 50)
                    case .effect(let e):
                        Text(e.glyph).font(.system(size: 24))
                            .frame(width: 50, height: 50)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                    if fav {
                        Image(systemName: "star.fill").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Nova.amber)
                            .padding(3).background(.black.opacity(0.7), in: Circle())
                            .offset(x: 3, y: -3)
                    }
                }
                .overlay(Circle().strokeBorder(on ? accent : .white.opacity(0.3), lineWidth: on ? 3 : 1).frame(width: 50, height: 50))
                .shadow(color: on ? accent.opacity(0.7) : .clear, radius: 8)
                Text(item.title).font(.caption2.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(on ? accent : .white)
                    .frame(maxWidth: 74)
            }
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            Button(fav ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: fav ? "star.slash" : "star") {
                toggleFavorite(item)
            }
        }
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityAction(named: fav ? "Retirer des favoris" : "Ajouter aux favoris") { toggleFavorite(item) }
    }

    private func toggleFavorite(_ item: LookItem) {
        if let i = favorites.firstIndex(of: item) { favorites.remove(at: i) } else { favorites.append(item) }
        LookFavorites.save(favorites)
        Haptics.success()
    }

    private func tabButton(_ c: LookCategory) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) { category = c }
        } label: {
            HStack(spacing: 4) {
                if c == .favorites { Image(systemName: "star.fill").font(.caption2) }
                Text(c.title)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(category == c ? .black : .white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(category == c ? AnyShapeStyle(Nova.cyan) : AnyShapeStyle(.black.opacity(0.45)), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Full-screen camera shared by the chat and Stories: photo or video, live filters and face effects,
/// optional gallery import, then the common editor before anything is sent or published.
struct CameraCaptureView: View {
    let initialMode: CaptureMode
    var purpose: MediaEditorPurpose = .message
    var onFinish: (DMDraft, String?) -> Void

    init(initialMode: CaptureMode, purpose: MediaEditorPurpose = .message, onFinish: @escaping (DMDraft, String?) -> Void) {
        self.initialMode = initialMode
        self.purpose = purpose
        self.onFinish = onFinish
    }

    /// Chat entry point (unchanged signature).
    init(initialMode: CaptureMode, onSend: @escaping (DMDraft) -> Void) {
        self.init(initialMode: initialMode, purpose: .message) { draft, _ in onSend(draft) }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model = CameraModel()
    @State private var mode: CaptureMode = .photo
    @State private var captured: DMDraft?
    @State private var showLooks = false
    @State private var showAR = false
    @State private var galleryItem: PhotosPickerItem?
    @State private var loadingGallery = false
    @State private var screenFlash = false

    private var maxDuration: Double { purpose == .story ? 60 : DMMediaPrep.maxDuration }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let captured {
                MediaEditorView(draft: captured, initialLook: model.look, purpose: purpose,
                                retakeTitle: "Recommencer", onRetake: {
                    discard(captured)
                    withAnimation(.easeOut(duration: 0.2)) { self.captured = nil }
                }, onCancel: {
                    discard(captured)
                    close()
                }, onFinish: { draft, visibility in
                    if case .video(let a) = captured, case .video(let b) = draft, a == b {} else { discard(captured) }
                    onFinish(draft, visibility)
                    close()
                })
                .transition(.opacity)
            } else {
                cameraLayer
            }
            if screenFlash { Color.white.ignoresSafeArea().allowsHitTesting(false) }
        }
        .statusBarHidden()
        .miniNovaTip(purpose == .story ? .firstStory : .camera)
        .onAppear { mode = initialMode; model.maxDuration = maxDuration }
        .task { await model.start(mode: initialMode) }
        .onDisappear { model.stop() }
        .onChange(of: showAR) { _, on in
            // ARKit a besoin de la caméra frontale : on libère la session classique pendant l'AR.
            if on { model.stop() } else if captured == nil { Task { await model.start(mode: mode) } }
        }
        .fullScreenCover(isPresented: $showAR) {
            ARMasksView { image in
                withAnimation(.easeOut(duration: 0.2)) { captured = .photo(image) }
            }
        }
        .onChange(of: mode) { _, m in Task { await model.modeChanged(m) } }
        .onChange(of: galleryItem) { _, item in
            guard let item else { return }
            galleryItem = nil
            Task { await importFromGallery(item) }
        }
    }

    private func discard(_ draft: DMDraft) {
        if case .video(let url) = draft, url.path.hasPrefix(FileManager.default.temporaryDirectory.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func close() {
        model.stop()
        dismiss()
    }

    private func importFromGallery(_ item: PhotosPickerItem) async {
        loadingGallery = true
        defer { loadingGallery = false }
        do {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                guard let picked = try await item.loadTransferable(type: PickedVideo.self) else {
                    throw NovaError("Impossible de lire cette vidéo.")
                }
                let d = await DMMediaPrep.duration(of: picked.url) ?? 0
                if d > maxDuration + 0.5 {
                    try? FileManager.default.removeItem(at: picked.url)
                    throw NovaError(purpose == .story ? "Vidéo trop longue : 60 secondes maximum pour une story." : "Vidéo trop longue : 3 minutes maximum.")
                }
                withAnimation(.easeOut(duration: 0.2)) { captured = .video(picked.url) }
            } else {
                let img = try await item.loadUIImage()
                withAnimation(.easeOut(duration: 0.2)) { captured = .photo(img) }
            }
        } catch {
            model.errorText = friendlyMessage(error)
            Haptics.error()
        }
    }

    @ViewBuilder
    private var cameraLayer: some View {
        switch model.status {
        case .denied:
            permissionState(icon: "camera.fill", title: "Accès à la caméra refusé",
                            text: "Autorisez la caméra dans Réglages pour prendre des photos et vidéos. Vous pouvez aussi choisir un média dans votre galerie.",
                            settings: true)
        case .unavailable:
            permissionState(icon: "video.slash.fill", title: "Aucune caméra disponible",
                            text: "Cet appareil n'a pas de caméra utilisable. Vous pouvez choisir une photo ou une vidéo dans votre galerie.",
                            settings: false)
        case .starting, .running:
            ZStack {
                CameraPreview(model: model).ignoresSafeArea()
                    .gesture(MagnifyGesture()
                        .onChanged { model.zoomChanged($0.magnification) }
                        .onEnded { _ in model.zoomEnded() })
                if model.status == .starting || loadingGallery { ProgressView().tint(.white) }
                VStack {
                    topBar
                    if model.look.effect != .none && model.faceCount == 0 && model.status == .running {
                        Label("Aucun visage détecté", systemImage: "face.dashed")
                            .font(.caption.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(.top, 6)
                            .transition(.opacity)
                    }
                    Spacer()
                    if let err = model.errorText {
                        Text(err).font(.footnote).foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Nova.danger.opacity(0.85), in: Capsule())
                            .padding(.horizontal, 20).padding(.bottom, 8)
                    }
                    if mode == .video && model.micDenied {
                        Button { openSettings() } label: {
                            Label("Micro refusé : la vidéo sera muette. Activer", systemImage: "mic.slash.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.black.opacity(0.55), in: Capsule())
                        }
                        .padding(.bottom, 8)
                    }
                    if showLooks && !model.recording {
                        LookStrip(look: $model.look)
                            .padding(.vertical, 10)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    bottomBar
                }
                .animation(.easeOut(duration: 0.2), value: model.faceCount == 0)
            }
        }
    }

    private func circleButton(_ icon: String, active: Bool = false, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(active ? Nova.cyan : .white)
                .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
        }
        .accessibilityLabel(label)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleButton("xmark", label: "Fermer la caméra") { close() }
            Spacer()
            if model.recording, let start = model.recordStart {
                TimelineView(.periodic(from: start, by: 0.5)) { ctx in
                    HStack(spacing: 6) {
                        Circle().fill(Nova.danger).frame(width: 8, height: 8)
                        Text(String.clock(ctx.date.timeIntervalSince(start)) + " / " + String.clock(maxDuration))
                            .font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.black.opacity(0.55), in: Capsule())
                }
            }
            Spacer()
            if (mode == .photo && model.hasFlash) || (mode == .video && model.hasTorch) {
                circleButton(model.flashOn ? "bolt.fill" : "bolt.slash.fill", active: model.flashOn,
                             label: model.flashOn ? "Flash activé" : "Flash désactivé") {
                    model.flashOn.toggle(); Haptics.tap()
                }
                .disabled(model.recording)
            }
            if mode == .photo && ARSupport.faceTracking && !model.recording {
                Button { Haptics.tap(); showAR = true } label: {
                    Image(systemName: "face.dashed").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("Masques de réalité augmentée")
            }
            if mode == .video && model.supports4K {
                Button { Task { await model.toggle4K() } } label: {
                    Text("4K").font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(model.uhd ? Nova.cyan : .white)
                        .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                        .overlay(Circle().strokeBorder(model.uhd ? Nova.cyan : .clear, lineWidth: 2))
                }
                .accessibilityLabel(model.uhd ? "Désactiver le 4K" : "Activer le 4K sans filtre")
                .disabled(model.recording)
            }
            circleButton("arrow.triangle.2.circlepath.camera", label: "Changer de caméra") {
                Task { await model.flip() }
            }
            .opacity(model.canFlip && !model.recording ? 1 : 0)
            .disabled(!model.canFlip || model.recording)
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private var bottomBar: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                ForEach(CaptureMode.allCases) { m in
                    Button {
                        withAnimation(.spring(response: 0.3)) { mode = m }
                        Haptics.tap()
                    } label: {
                        Text(m.title).font(.subheadline.weight(.semibold))
                            .foregroundStyle(mode == m ? .black : .white)
                            .padding(.horizontal, 16).padding(.vertical, 7)
                            .background { if mode == m { Capsule().fill(Nova.cyan) } }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(.black.opacity(0.45), in: Capsule())
            .opacity(model.recording ? 0 : 1)
            .disabled(model.recording)

            HStack {
                PhotosPicker(selection: $galleryItem, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible) {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 52, height: 52).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityLabel("Choisir dans la galerie")
                .opacity(model.recording ? 0 : 1)
                .disabled(model.recording || loadingGallery)
                Spacer()
                Button(action: shutter) {
                    ZStack {
                        Circle().strokeBorder(.white, lineWidth: 4).frame(width: 78, height: 78)
                        if mode == .video {
                            RoundedRectangle(cornerRadius: model.recording ? 8 : 31, style: .continuous)
                                .fill(Nova.danger)
                                .frame(width: model.recording ? 30 : 62, height: model.recording ? 30 : 62)
                        } else {
                            Circle().fill(.white).frame(width: 62, height: 62)
                        }
                    }
                    .animation(.spring(response: 0.25), value: model.recording)
                }
                .buttonStyle(PressableStyle())
                .disabled(model.status != .running || model.busy)
                .accessibilityLabel(mode == .photo ? "Prendre la photo" : (model.recording ? "Arrêter l'enregistrement" : "Filmer"))
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.3)) { showLooks.toggle() }
                    Haptics.tap()
                } label: {
                    Image(systemName: "camera.filters").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(showLooks || !model.look.isIdentity ? Nova.cyan : .white)
                        .frame(width: 52, height: 52).background(.black.opacity(0.45), in: Circle())
                        .overlay(Circle().strokeBorder(showLooks ? Nova.cyan : .clear, lineWidth: 2))
                }
                .accessibilityLabel("Filtres et effets")
                .opacity(model.recording ? 0 : (model.uhd ? 0.35 : 1))
                .disabled(model.recording || model.uhd)
            }
            .padding(.horizontal, 30)
        }
        .padding(.bottom, 24)
    }

    private func shutter() {
        model.errorText = nil
        switch mode {
        case .photo:
            Task {
                // Front camera: a white screen flash lights the face.
                let useScreenFlash = model.flashOn && model.isFrontCamera
                if useScreenFlash {
                    screenFlash = true
                    try? await Task.sleep(for: .milliseconds(180))
                }
                let img = await model.takePhoto()
                screenFlash = false
                if let img {
                    withAnimation(.easeOut(duration: 0.2)) { captured = .photo(img) }
                }
            }
        case .video:
            if model.recording {
                model.stopRecording()
            } else {
                model.startRecording { url in
                    withAnimation(.easeOut(duration: 0.2)) { captured = .video(url) }
                }
            }
        }
    }

    private func permissionState(icon: String, title: String, text: String, settings: Bool) -> some View {
        VStack(spacing: 16) {
            HStack {
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).glass(22)
                }
                .accessibilityLabel("Fermer")
                Spacer()
            }
            .padding(.horizontal, 16)
            Spacer()
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Nova.cyan)
                .frame(width: 92, height: 92).glass(46, glow: true)
            Text(title).font(.title3.bold()).foregroundStyle(.white)
            Text(text).font(.subheadline).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if let err = model.errorText {
                Text(err).font(.footnote).foregroundStyle(Nova.danger).multilineTextAlignment(.center).padding(.horizontal, 32)
            }
            if settings {
                GradientButton(title: "Ouvrir les Réglages") { openSettings() }
                    .padding(.horizontal, 40).padding(.top, 6)
            }
            PhotosPicker(selection: $galleryItem, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible) {
                HStack(spacing: 8) {
                    if loadingGallery { ProgressView().tint(.white) }
                    Label("Choisir dans la galerie", systemImage: "photo.on.rectangle")
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 52)
                .glass(26)
            }
            .padding(.horizontal, 40)
            .disabled(loadingGallery)
            Spacer()
        }
        .background(NovaBackground(intensity: 0.6).ignoresSafeArea())
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}
