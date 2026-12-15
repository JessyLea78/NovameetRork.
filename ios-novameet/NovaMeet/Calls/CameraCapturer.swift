@preconcurrency import AVFoundation
import WebRTC

/// Feeds camera frames into a WebRTC video source with a plain AVCaptureSession.
/// Unlike RTCCameraVideoCapturer it never forces an active format or frame duration on the device,
/// which external cameras (and some built-in configurations) reject with an exception.
nonisolated final class CameraCapturer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let source: RTCVideoSource
    private let rtcCapturer: RTCVideoCapturer
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "app.novameet.camera")
    private var rotation: RTCVideoRotation = ._0
    // Filtres LIVE : identité par défaut, donc les appels ne sont jamais modifiés.
    private let lookLock = NSLock()
    private var look = FilterLook()
    private let tracker = FaceTracker()
    private var pool: CVPixelBufferPool?
    private var poolSize = CGSize.zero

    func setLook(_ value: FilterLook) {
        lookLock.lock(); look = value; lookLock.unlock()
        if value.isIdentity { tracker.reset() }
    }

    private func filtered(_ source: CVPixelBuffer, look: FilterLook) -> CVPixelBuffer? {
        var image = CIImage(cvPixelBuffer: source)
        let side = max(image.extent.width, image.extent.height)
        if side > 1280 {
            let s = 1280 / side
            image = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let size = CGSize(width: image.extent.width.rounded(), height: image.extent.height.rounded())
        let faces = look.needsFaces && rotation == ._0 ? tracker.faces(for: image, every: 2, maxSide: 480) : []
        let out = NovaImaging.apply(look, to: image, faces: faces)
        if pool == nil || poolSize != size {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
            ]
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p)
            pool = p; poolSize = size
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { return nil }
        NovaImaging.context.render(out, to: buffer, bounds: CGRect(origin: .zero, size: size), colorSpace: nil)
        return buffer
    }

    init(source: RTCVideoSource) {
        self.source = source
        self.rtcCapturer = RTCVideoCapturer(delegate: source)
        super.init()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// Starts (or switches to) `device`. Returns false if the device cannot be opened.
    func start(device: AVCaptureDevice) -> Bool {
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            print("[NovaMeet] camera input unavailable for \(device.localizedName)")
            return false
        }
        session.beginConfiguration()
        for old in session.inputs { session.removeInput(old) }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            print("[NovaMeet] camera input rejected for \(device.localizedName)")
            return false
        }
        session.addInput(input)
        if session.outputs.isEmpty, session.canAddOutput(output) { session.addOutput(output) }
        // Best capture the device offers (1080p first); WebRTC's encoder then scales down on weak networks.
        for preset in [AVCaptureSession.Preset.hd1920x1080, .hd1280x720, .vga640x480, .high, .medium] where session.canSetSessionPreset(preset) {
            session.sessionPreset = preset
            break
        }
        if device.deviceType != .external { Self.tune(device) }
        // Portrait app: rotate the pixels in the pipeline when the camera supports it.
        rotation = ._0
        if let connection = output.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            } else if device.deviceType != .external {
                rotation = ._90
            }
            if connection.isVideoMirroringSupported { connection.automaticallyAdjustsVideoMirroring = false; connection.isVideoMirrored = false }
        }
        session.commitConfiguration()
        let session = self.session
        queue.async { if !session.isRunning { session.startRunning() } }
        return true
    }

    /// Continuous autofocus / exposure / white balance and a steady 30 fps on built-in cameras.
    /// Only values the active format reports as supported are applied (never on external cameras).
    private static func tune(_ device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isSmoothAutoFocusSupported { device.isSmoothAutoFocusEnabled = true }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
        if device.isLowLightBoostSupported { device.automaticallyEnablesLowLightBoostWhenAvailable = true }
        let fps: Double = 30
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= fps && fps <= $0.maxFrameRate }) {
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        }
    }

    func stop() {
        let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let seconds = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let timeNs = Int64(seconds.isFinite ? seconds * 1_000_000_000 : Double(DispatchTime.now().uptimeNanoseconds))
        lookLock.lock(); let current = look; lookLock.unlock()
        let outBuffer = current.isIdentity ? pixelBuffer : (filtered(pixelBuffer, look: current) ?? pixelBuffer)
        let frame = RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: outBuffer), rotation: rotation, timeStampNs: timeNs)
        source.capturer(rtcCapturer, didCapture: frame)
    }
}
