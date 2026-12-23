import Foundation
import AVFoundation
import WebRTC

/// Thin wrapper around one RTCPeerConnection for a 1:1 call.
/// WebRTC calls its delegate on its own signaling thread; every event is forwarded to the main actor.
nonisolated final class WebRTCClient: NSObject, @unchecked Sendable {
    struct Events {
        var onCandidate: @MainActor (SignalPayload) -> Void = { _ in }
        var onConnectionState: @MainActor (RTCIceConnectionState) -> Void = { _ in }
        var onRemoteVideo: @MainActor (RTCVideoTrack) -> Void = { _ in }
        var onControl: @MainActor ([String: Bool]) -> Void = { _ in }
        var onControlOpen: @MainActor () -> Void = {}
    }

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(),
                                        decoderFactory: RTCDefaultVideoDecoderFactory())
    }()

    let video: Bool
    private let peer: RTCPeerConnection
    private let events: Events
    private var control: RTCDataChannel?
    private(set) var localAudio: RTCAudioTrack?
    private(set) var localVideo: RTCVideoTrack?
    private var videoSource: RTCVideoSource?
    private var capturer: CameraCapturer?
    private(set) var usingFrontCamera = true
    private var remoteDescriptionSet = false
    private var pendingCandidates: [RTCIceCandidate] = []

    init?(iceServers: [IceServersResponse.Server], video: Bool, events: Events) {
        let config = RTCConfiguration()
        config.iceServers = iceServers.map { RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential) }
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: ["DtlsSrtpKeyAgreement": kRTCMediaConstraintsValueTrue])
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: nil) else { return nil }
        self.peer = pc
        self.video = video
        self.events = events
        super.init()
        pc.delegate = self
        addLocalMedia()
        // Negotiated control channel (same id on both sides): carries "camera on/off" and "mic on/off".
        let dc = RTCDataChannelConfiguration()
        dc.isNegotiated = true
        dc.channelId = 0
        control = pc.dataChannel(forLabel: "ctl", configuration: dc)
        control?.delegate = self
    }

    // MARK: Media

    private func addLocalMedia() {
        let audioSource = Self.factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        let audio = Self.factory.audioTrack(with: audioSource, trackId: "audio0")
        peer.add(audio, streamIds: ["nova"])
        localAudio = audio
        guard video else { return }
        let source = Self.factory.videoSource()
        let track = Self.factory.videoTrack(with: source, trackId: "video0")
        if let sender = peer.add(track, streamIds: ["nova"]) {
            // Up to 1080p30 on good links; congestion control lowers resolution first, then frame rate.
            let params = sender.parameters
            params.degradationPreference = NSNumber(value: RTCDegradationPreference.balanced.rawValue)
            for enc in params.encodings {
                enc.maxBitrateBps = NSNumber(value: 3_500_000)
                enc.minBitrateBps = NSNumber(value: 150_000)
                enc.maxFramerate = NSNumber(value: 30)
                enc.networkPriority = .high
            }
            sender.parameters = params
        }
        videoSource = source
        localVideo = track
        capturer = CameraCapturer(source: source)
    }

    /// Cameras, including the external camera the cloud simulator injects.
    private static func device(front: Bool) -> AVCaptureDevice? {
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                                       mediaType: .video, position: .unspecified)
        let devices = session.devices
        return devices.first { $0.position == (front ? .front : .back) } ?? devices.first
    }

    /// Computed once: the call screen reads it on every render.
    static let hasMultipleCameras: Bool =
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified)
            .devices.count > 1

    /// Returns false when no camera is available on this device.
    @discardableResult
    func startCamera(front: Bool = true) -> Bool {
        guard let capturer, let device = Self.device(front: front) else { return false }
        guard capturer.start(device: device) else { return false }
        usingFrontCamera = device.position != .back
        return true
    }

    func stopCamera() {
        capturer?.stop()
    }

    func switchCamera() {
        startCamera(front: !usingFrontCamera)
    }

    func setMicEnabled(_ on: Bool) {
        localAudio?.isEnabled = on
        sendControl(["mic": on])
    }

    func setCameraEnabled(_ on: Bool) {
        localVideo?.isEnabled = on
        if on { startCamera(front: usingFrontCamera) } else { stopCamera() }
        sendControl(["cam": on])
    }

    func sendControl(_ state: [String: Bool]) {
        guard let control, control.readyState == .open,
              let data = try? JSONSerialization.data(withJSONObject: state) else { return }
        control.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    // MARK: Signaling

    private var offerConstraints: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: [
            kRTCMediaConstraintsOfferToReceiveAudio: kRTCMediaConstraintsValueTrue,
            kRTCMediaConstraintsOfferToReceiveVideo: video ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
        ], optionalConstraints: nil)
    }

    var isStable: Bool { peer.signalingState == .stable }

    func makeOffer() async throws -> String {
        let sdp = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            peer.offer(for: offerConstraints) { sdp, error in
                if let sdp { cont.resume(returning: sdp) } else { cont.resume(throwing: error ?? NovaError("Offre WebRTC impossible.")) }
            }
        }
        try await setLocal(sdp)
        return sdp.sdp
    }

    /// ICE restart renegotiation keeps the existing peer and media tracks while refreshing candidates.
    func makeIceRestartOffer() async throws -> String {
        let constraints = RTCMediaConstraints(mandatoryConstraints: [
            kRTCMediaConstraintsOfferToReceiveAudio: kRTCMediaConstraintsValueTrue,
            kRTCMediaConstraintsOfferToReceiveVideo: video ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
        ], optionalConstraints: ["IceRestart": kRTCMediaConstraintsValueTrue])
        let sdp = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            peer.offer(for: constraints) { sdp, error in
                if let sdp { cont.resume(returning: sdp) } else { cont.resume(throwing: error ?? NovaError("Redémarrage ICE impossible.")) }
            }
        }
        try await setLocal(sdp)
        return sdp.sdp
    }

    func makeAnswer() async throws -> String {
        let sdp = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            peer.answer(for: offerConstraints) { sdp, error in
                if let sdp { cont.resume(returning: sdp) } else { cont.resume(throwing: error ?? NovaError("Réponse WebRTC impossible.")) }
            }
        }
        try await setLocal(sdp)
        return sdp.sdp
    }

    private func setLocal(_ sdp: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            peer.setLocalDescription(sdp) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
    }

    func setRemote(sdp: String, isOffer: Bool) async throws {
        let desc = RTCSessionDescription(type: isOffer ? .offer : .answer, sdp: sdp)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            peer.setRemoteDescription(desc) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
        remoteDescriptionSet = true
        let queued = pendingCandidates
        pendingCandidates = []
        for c in queued { addIce(c) }
        findRemoteVideo()
    }

    func addRemoteCandidate(_ p: SignalPayload) {
        guard let sdp = p.candidate else { return }
        let c = RTCIceCandidate(sdp: sdp, sdpMLineIndex: p.sdpMLineIndex ?? 0, sdpMid: p.sdpMid)
        if remoteDescriptionSet { addIce(c) } else { pendingCandidates.append(c) }
    }

    private func addIce(_ c: RTCIceCandidate) {
        peer.add(c) { error in
            if let error { print("[NovaMeet] addIceCandidate failed: \(error)") }
        }
    }

    private func findRemoteVideo() {
        guard video else { return }
        if let track = peer.transceivers.first(where: { $0.mediaType == .video })?.receiver.track as? RTCVideoTrack {
            let cb = events.onRemoteVideo
            Task { @MainActor in cb(track) }
        }
    }

    func close() {
        capturer?.stop()
        control?.close()
        peer.close()
    }
}

extension WebRTCClient: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        let cb = events.onConnectionState
        Task { @MainActor in cb(newState) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        let payload = SignalPayload(sdp: nil, candidate: candidate.sdp, sdpMid: candidate.sdpMid, sdpMLineIndex: candidate.sdpMLineIndex)
        let cb = events.onCandidate
        Task { @MainActor in cb(payload) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) {
        if let track = rtpReceiver.track as? RTCVideoTrack {
            let cb = events.onRemoteVideo
            Task { @MainActor in cb(track) }
        }
    }
}

extension WebRTCClient: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        guard dataChannel.readyState == .open else { return }
        let cb = events.onControlOpen
        Task { @MainActor in cb() }
    }
    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let obj = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Bool] else { return }
        let cb = events.onControl
        Task { @MainActor in cb(obj) }
    }
}
