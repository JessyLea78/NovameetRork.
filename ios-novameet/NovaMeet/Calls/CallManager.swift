import Foundation
import AVFoundation
import CallKit
import StoreKit
import UIKit
import Supabase
import WebRTC

/// Owns the single active 1:1 call: Supabase signaling, the WebRTC peer, CallKit and the audio session.
/// Nothing here is simulated: when a step fails the call ends with the real reason.
@Observable
final class CallManager: NSObject {
    static let shared = CallManager()

    enum Phase: Equatable {
        case calling        // outgoing, the other phone is ringing
        case incoming       // ringing on this phone
        case connecting     // accepted, peers are connecting
        case connected
        case reconnecting
        case ended(String)
    }

    // MARK: Observable call state (read by CallView)
    private(set) var call: CallRow?
    private(set) var peer: Profile?
    private(set) var peerName = ""
    private(set) var phase: Phase = .ended("")
    private(set) var connectedAt: Date?
    private(set) var muted = false
    private(set) var speakerOn = false
    private(set) var cameraOn = false
    private(set) var cameraAvailable = true
    private(set) var remoteCameraOn = true
    private(set) var remoteMicOn = true
    private(set) var localVideo: RTCVideoTrack?
    private(set) var remoteVideo: RTCVideoTrack?
    private(set) var notice: String?
    var isPresented: Bool { call != nil }
    var isOutgoing: Bool { call?.callerId == myId }
    var isVideo: Bool { call?.isVideo ?? false }

    // MARK: Internals
    private var myId: UUID?
    private var listeningFor: UUID?
    private var rtc: WebRTCClient?
    private var iceServers: [IceServersResponse.Server]?
    private var seenSignals = Set<UUID>()
    private var pendingOffer: String?
    private var pendingCandidates: [SignalPayload] = []
    private var answering = false
    private var signalTask: Task<Void, Never>?
    private var signalChannel: RealtimeChannelV2?
    private var listenTask: Task<Void, Never>?
    private var listenChannel: RealtimeChannelV2?
    private var heartbeatTask: Task<Void, Never>?
    private var ringTimeoutTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var iceRestartTask: Task<Void, Never>?
    private var iceRestartAttempts = 0
    private var ringHapticsTask: Task<Void, Never>?
    private var dismissTask: Task<Void, Never>?
    private var reportedToCallKit = Set<UUID>()

    // MARK: CallKit
    /// Apple does not allow CallKit in mainland China; the simulator has no telephony UI either.
    /// In both cases calls use NovaMeet's own full-screen ringing screen.
    private(set) var useCallKit: Bool
    private var provider: CXProvider?
    private let callController = CXCallController()
    private static let callKitKey = "nova.callkit.allowed"

    override init() {
        #if targetEnvironment(simulator)
        useCallKit = false
        #else
        useCallKit = UserDefaults.standard.object(forKey: Self.callKitKey) as? Bool ?? true
        #endif
        super.init()
        let audio = RTCAudioSession.sharedInstance()
        audio.useManualAudio = true
        audio.isAudioEnabled = false
        if useCallKit { makeProvider() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            _ = MainActor.assumeIsolated { Task { await self?.checkIncoming() } }
        }
    }

    private func makeProvider() {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = false
        if SoundCenter.shared.enabled && SoundCenter.shared.calls { config.ringtoneSound = "nova_ring.caf" }
        let p = CXProvider(configuration: config)
        p.setDelegate(self, queue: .main)
        provider = p
    }

    /// Refreshes the China check from the App Store storefront (takes effect at the next launch if it changes).
    private func refreshCallKitAvailability() async {
        #if !targetEnvironment(simulator)
        guard let code = await Storefront.current?.countryCode else { return }
        let allowed = code != "CHN"
        UserDefaults.standard.set(allowed, forKey: Self.callKitKey)
        if !allowed && call == nil {
            useCallKit = false
            provider?.invalidate()
            provider = nil
        }
        #endif
    }

    // MARK: Session lifecycle

    func start(userId: UUID) async {
        guard listeningFor != userId else { return }
        if listeningFor != nil { await stop() }
        listeningFor = userId
        myId = userId
        await refreshCallKitAvailability()
        PushCenter.shared.activate(voip: useCallKit)
        listenTask = Task { [weak self] in await self?.listen(userId: userId) }
        await checkIncoming()
    }

    func stop() async {
        if call != nil { await hangUp() }
        listenTask?.cancel()
        listenTask = nil
        if let ch = listenChannel { await ch.unsubscribe() }
        listenChannel = nil
        listeningFor = nil
        myId = nil
    }

    private func listen(userId: UUID) async {
        let uid = userId.uuidString.lowercased()
        let ch = Supa.base.channel("calls-\(uid)-\(UUID().uuidString.prefix(6))")
        let incomingInserts = ch.postgresChange(InsertAction.self, schema: "public", table: "calls", filter: "callee_id=eq.\(uid)")
        let incomingUpdates = ch.postgresChange(UpdateAction.self, schema: "public", table: "calls", filter: "callee_id=eq.\(uid)")
        let outgoingUpdates = ch.postgresChange(UpdateAction.self, schema: "public", table: "calls", filter: "caller_id=eq.\(uid)")
        do { try await ch.subscribeWithError() } catch {
            print("[NovaMeet] calls realtime failed: \(error)")
            return
        }
        listenChannel = ch
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await a in incomingInserts { await self.rowChanged(a.record) } }
            group.addTask { for await a in incomingUpdates { await self.rowChanged(a.record) } }
            group.addTask { for await a in outgoingUpdates { await self.rowChanged(a.record) } }
        }
    }

    private func rowChanged(_ record: [String: AnyJSON]) async {
        guard let raw = record["id"]?.stringValue, let id = UUID(uuidString: raw),
              let row = try? await API.call(id) else { return }
        await handle(row)
    }

    /// Catches a call that rang while realtime was disconnected (app in background, network switch).
    func checkIncoming() async {
        guard myId != nil, UIApplication.shared.applicationState == .active,
              let row = try? await API.incomingRingingCalls().first else { return }
        await handle(row)
    }

    private func handle(_ row: CallRow) async {
        if let current = call, current.id == row.id {
            call = row
            await statusChanged(row)
            return
        }
        // A new call ringing for me.
        guard row.status == "ringing", row.calleeId == myId, row.createdAt > Date().addingTimeInterval(-45) else { return }
        if call != nil {
            if case .ended = phase {
                dismissNow()
            } else {
                _ = try? await API.updateCall(row.id, "busy")
                return
            }
        }
        await presentIncoming(row, callerName: nil)
    }

    private func presentIncoming(_ row: CallRow, callerName: String?) async {
        if myId == nil { myId = Supa.auth.currentUser?.id }
        resetState()
        call = row
        phase = .incoming
        peerName = callerName ?? ""
        let profile = try? await API.profile(row.callerId)
        peer = profile
        if let profile { peerName = profile.name }
        if useCallKit, !reportedToCallKit.contains(row.id) {
            reportIncomingToCallKit(row, name: peerName) { _ in }
        } else if !useCallKit {
            startRingHaptics()
        }
        await openSignals(row.id)
        Task { iceServers = try? await API.iceServers() }
        ringTimeoutTask = Task { [weak self] in
            let remaining = max(1, 45 - Date().timeIntervalSince(row.createdAt))
            try? await Task.sleep(for: .seconds(remaining))
            guard let self, !Task.isCancelled, self.call?.id == row.id, self.phase == .incoming else { return }
            _ = try? await API.updateCall(row.id, "missed")
            await self.teardown("Appel manqué", reportReason: .unanswered)
        }
    }

    // MARK: Outgoing

    func startCall(to other: Profile, video: Bool) async {
        guard call == nil else {
            ToastCenter.shared?.show("Un appel est déjà en cours.", error: true)
            return
        }
        guard await Self.requestMic() else {
            ToastCenter.shared?.show("NovaMeet a besoin du micro pour appeler. Autorisez-le dans Réglages > NovaMeet.", error: true)
            return
        }
        var camGranted = false
        if video { camGranted = await Self.requestCamera() }
        let row: CallRow
        do { row = try await API.startCall(to: other.id, video: video) }
        catch {
            ToastCenter.shared?.show(friendlyCallMessage(error), error: true)
            return
        }
        resetState()
        call = row
        peer = other
        peerName = other.name
        Haptics.tap()
        if row.status == "busy" {
            phase = .ended("\(other.firstName ?? other.name) est déjà en ligne")
            scheduleDismiss()
            return
        }
        phase = .calling
        if video && !camGranted { notice = "Caméra non autorisée : l'appel continue en audio. Réglages > NovaMeet pour l'activer." }
        if useCallKit, let provider {
            let handle = CXHandle(type: .generic, value: other.username)
            let action = CXStartCallAction(call: row.id, handle: handle)
            action.isVideo = video
            action.contactIdentifier = other.name
            reportedToCallKit.insert(row.id)
            do { try await callController.request(CXTransaction(action: action)) }
            catch {
                print("[NovaMeet] CallKit start failed: \(error)")
                reportedToCallKit.remove(row.id)
            }
            _ = provider
        }
        if !useCallKit || !reportedToCallKit.contains(row.id) { activateAudioManually() }
        API.notifyPush(call: row.id)
        ringTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(45))
            guard let self, !Task.isCancelled, self.call?.id == row.id, self.phase == .calling || self.phase == .connecting,
                  self.connectedAt == nil, self.call?.status == "ringing" else { return }
            _ = try? await API.updateCall(row.id, "missed")
            await self.teardown("Pas de réponse", reportReason: .unanswered)
        }
        await openSignals(row.id)
        do {
            let servers = try await API.iceServers()
            guard call?.id == row.id else { return }
            try makePeer(servers: servers, video: video, startCamera: camGranted)
            guard let rtc else { return }
            let offer = try await rtc.makeOffer()
            try await API.sendSignal(row.id, kind: "offer", payload: SignalPayload(sdp: offer))
        } catch {
            guard call?.id == row.id else { return }
            _ = try? await API.updateCall(row.id, "fail")
            await teardown(friendlyMessage(error), reportReason: .failed)
        }
    }

    // MARK: Incoming answer / decline

    /// Accept from NovaMeet's own screen. With CallKit the answer goes through the system so both stay in sync.
    func accept() {
        guard let row = call, phase == .incoming else { return }
        if useCallKit, reportedToCallKit.contains(row.id) {
            callController.request(CXTransaction(action: CXAnswerCallAction(call: row.id))) { error in
                if let error {
                    print("[NovaMeet] CallKit answer failed: \(error)")
                    Task { @MainActor in await self.performAnswer(viaCallKit: false) }
                }
            }
        } else {
            Task { await performAnswer(viaCallKit: false) }
        }
    }

    private func performAnswer(viaCallKit: Bool) async {
        guard let row = call, phase == .incoming, !answering else { return }
        answering = true
        defer { answering = false }
        stopRingHaptics()
        ringTimeoutTask?.cancel()
        guard await Self.requestMic() else {
            _ = try? await API.updateCall(row.id, "decline")
            await teardown("Micro non autorisé. Réglages > NovaMeet pour répondre aux appels.", reportReason: .failed)
            return
        }
        var camGranted = false
        if row.isVideo { camGranted = await Self.requestCamera() }
        phase = .connecting
        do {
            let updated = try await API.updateCall(row.id, "accept")
            call = updated
            guard updated.status == "accepted" else {
                await statusChanged(updated)
                return
            }
            if !viaCallKit { activateAudioManually() }
            if row.isVideo && !camGranted { notice = "Caméra non autorisée : vous êtes en audio. Réglages > NovaMeet pour l'activer." }
            let servers: [IceServersResponse.Server]
            if let cached = iceServers { servers = cached } else { servers = try await API.iceServers() }
            guard call?.id == row.id else { return }
            try makePeer(servers: servers, video: row.isVideo, startCamera: camGranted)
            // Pick up anything that arrived before realtime was attached.
            if let signals = try? await API.signals(row.id) { for s in signals { await process(s) } }
            await answerIfReady()
            startHeartbeat()
            startConnectTimeout()
        } catch {
            guard call?.id == row.id else { return }
            _ = try? await API.updateCall(row.id, "fail")
            await teardown(friendlyMessage(error), reportReason: .failed)
        }
    }

    func decline() {
        hangUpFromUI()
    }

    // MARK: Controls

    func hangUpFromUI() {
        guard let row = call else { return }
        if case .ended = phase { dismissNow(); return }
        if useCallKit, reportedToCallKit.contains(row.id) {
            callController.request(CXTransaction(action: CXEndCallAction(call: row.id))) { error in
                if error != nil { Task { @MainActor in await self.hangUp(fromCallKit: false) } }
            }
        } else {
            Task { await hangUp() }
        }
    }

    /// fromCallKit: the system already knows the call ended (CXEndCallAction), so it is not told again.
    func hangUp(fromCallKit: Bool = false) async {
        guard let row = call else { return }
        if case .ended = phase { return }
        let action: String
        switch phase {
        case .incoming: action = "decline"
        case .calling: action = "cancel"
        default: action = "end"
        }
        let reason = action == "decline" ? "Appel refusé" : "Appel terminé"
        await teardown(reason, reportReason: fromCallKit ? nil : .remoteEnded)
        _ = try? await API.updateCall(row.id, action)
    }

    func toggleMute() {
        let target = !muted
        if useCallKit, let row = call, reportedToCallKit.contains(row.id) {
            callController.request(CXTransaction(action: CXSetMutedCallAction(call: row.id, muted: target))) { error in
                if error != nil { Task { @MainActor in self.setMuted(target) } }
            }
        } else {
            setMuted(target)
        }
        Haptics.soft()
    }

    private func setMuted(_ on: Bool) {
        muted = on
        rtc?.setMicEnabled(!on)
    }

    func toggleSpeaker() {
        speakerOn.toggle()
        applySpeaker()
        Haptics.soft()
    }

    func toggleCamera() {
        guard rtc != nil, cameraAvailable else {
            notice = "Aucune caméra disponible sur cet appareil."
            return
        }
        if !cameraOn {
            Task {
                guard await Self.requestCamera() else {
                    notice = "Caméra non autorisée. Réglages > NovaMeet pour l'activer."
                    return
                }
                cameraOn = true
                rtc?.setCameraEnabled(true)
            }
        } else {
            cameraOn = false
            rtc?.setCameraEnabled(false)
        }
        Haptics.soft()
    }

    func switchCamera() {
        rtc?.switchCamera()
        Haptics.soft()
    }

    var canSwitchCamera: Bool { cameraOn && WebRTCClient.hasMultipleCameras }

    func clearNotice() { notice = nil }

    // MARK: Peer

    private func makePeer(servers: [IceServersResponse.Server], video: Bool, startCamera: Bool) throws {
        var events = WebRTCClient.Events()
        let callId = call?.id
        events.onCandidate = { [weak self] payload in
            guard let self, let callId, self.call?.id == callId else { return }
            Task { try? await API.sendSignal(callId, kind: "candidate", payload: payload) }
        }
        events.onConnectionState = { [weak self] state in self?.iceStateChanged(state) }
        events.onRemoteVideo = { [weak self] track in self?.remoteVideo = track }
        events.onControl = { [weak self] state in
            if let cam = state["cam"] { self?.remoteCameraOn = cam }
            if let mic = state["mic"] { self?.remoteMicOn = mic }
        }
        events.onControlOpen = { [weak self] in self?.sendLocalState() }
        guard let client = WebRTCClient(iceServers: servers, video: video, events: events) else {
            throw NovaError("Impossible d'initialiser l'appel sur cet appareil.")
        }
        rtc = client
        localVideo = client.localVideo
        if video {
            if startCamera, client.startCamera(front: true) {
                cameraOn = true
            } else {
                cameraOn = false
                client.localVideo?.isEnabled = false
                cameraAvailable = startCamera ? false : true
                if startCamera { notice = "Aucune caméra disponible : l'appel continue en audio." }
            }
        }
        for c in pendingCandidates { client.addRemoteCandidate(c) }
        pendingCandidates = []
    }

    private func sendLocalState() {
        rtc?.sendControl(["cam": cameraOn, "mic": !muted])
    }

    private func iceStateChanged(_ state: RTCIceConnectionState) {
        guard call != nil else { return }
        if case .ended = phase { return }
        switch state {
        case .connected, .completed:
            reconnectTask?.cancel()
            iceRestartTask?.cancel(); iceRestartTask = nil
            iceRestartAttempts = 0
            if connectedAt == nil {
                connectedAt = Date()
                Haptics.success()
                if let row = call, isOutgoing, useCallKit, reportedToCallKit.contains(row.id) {
                    provider?.reportOutgoingCall(with: row.id, connectedAt: connectedAt)
                }
                if isOutgoing { startHeartbeat() }
            }
            phase = .connected
            sendLocalState()
        case .disconnected, .failed:
            phase = .reconnecting
            scheduleIceRestartIfNeeded()
            reconnectTask?.cancel()
            let callId = call?.id
            reconnectTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(18))
                guard let self, !Task.isCancelled, self.call?.id == callId,
                      self.phase == .reconnecting, let row = self.call else { return }
                _ = try? await API.updateCall(row.id, "fail")
                await self.teardown("Connexion perdue. Vérifiez votre réseau puis relancez l’appel.", reportReason: .failed)
            }
        default:
            break
        }
    }

    private func scheduleIceRestartIfNeeded() {
        guard isOutgoing, iceRestartTask == nil, iceRestartAttempts < 2,
              let row = call, let rtc else { return }
        iceRestartAttempts += 1
        let callId = row.id
        iceRestartTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, self.call?.id == callId,
                  self.phase == .reconnecting, let peer = self.rtc, peer.isStable else {
                self.iceRestartTask = nil
                return
            }
            do {
                let offer = try await peer.makeIceRestartOffer()
                guard self.call?.id == callId, self.phase == .reconnecting else {
                    self.iceRestartTask = nil
                    return
                }
                try await API.sendSignal(callId, kind: "offer", payload: SignalPayload(sdp: offer))
            } catch {
                print("[NovaMeet] ICE restart offer failed: \(error)")
            }
            self.iceRestartTask = nil
        }
    }

    // MARK: Signaling

    private func openSignals(_ callId: UUID) async {
        let id = callId.uuidString.lowercased()
        let ch = Supa.base.channel("signals-\(id)-\(UUID().uuidString.prefix(6))")
        let inserts = ch.postgresChange(InsertAction.self, schema: "public", table: "call_signals", filter: "call_id=eq.\(id)")
        do { try await ch.subscribeWithError() } catch {
            print("[NovaMeet] signal realtime failed: \(error)")
        }
        signalChannel = ch
        signalTask = Task { [weak self] in
            for await _ in inserts {
                guard let self, self.call?.id == callId else { return }
                await self.pullSignals(callId)
            }
        }
        await pullSignals(callId)
    }

    private func pullSignals(_ callId: UUID) async {
        guard let rows = try? await API.signals(callId) else { return }
        for s in rows { await process(s) }
    }

    private func process(_ s: CallSignalRow) async {
        guard s.senderId != myId, !seenSignals.contains(s.id), s.callId == call?.id else { return }
        seenSignals.insert(s.id)
        switch s.kind {
        case "offer":
            pendingOffer = s.payload.sdp
            await answerIfReady()
        case "answer":
            guard isOutgoing, let sdp = s.payload.sdp, let rtc else { return }
            do { try await rtc.setRemote(sdp: sdp, isOffer: false) }
            catch { print("[NovaMeet] set answer failed: \(error)") }
            if phase == .calling { phase = .connecting }
        case "candidate":
            if let rtc { rtc.addRemoteCandidate(s.payload) } else { pendingCandidates.append(s.payload) }
        default: break
        }
    }

    private func answerIfReady() async {
        guard !isOutgoing, let row = call, row.status == "accepted", let rtc, let offer = pendingOffer else { return }
        pendingOffer = nil
        do {
            try await rtc.setRemote(sdp: offer, isOffer: true)
            let answer = try await rtc.makeAnswer()
            try await API.sendSignal(row.id, kind: "answer", payload: SignalPayload(sdp: answer))
        } catch {
            _ = try? await API.updateCall(row.id, "fail")
            await teardown(friendlyMessage(error), reportReason: .failed)
        }
    }

    // MARK: Status from the server

    private func statusChanged(_ row: CallRow) async {
        if case .ended = phase { return }
        switch row.status {
        case "accepted":
            if isOutgoing {
                ringTimeoutTask?.cancel()
                if phase == .calling { phase = .connecting }
                startConnectTimeout()
            } else if phase == .incoming && !answering {
                await teardown("Répondu sur un autre appareil", reportReason: .answeredElsewhere)
            }
        case "declined":
            await teardown(isOutgoing ? "\(peer?.firstName ?? peerName) a refusé l'appel" : "Appel refusé", reportReason: .remoteEnded)
        case "missed": await teardown(isOutgoing ? "Pas de réponse" : "Appel manqué", reportReason: .unanswered)
        case "canceled": await teardown("Appel manqué", reportReason: .remoteEnded)
        case "busy": await teardown("\(peer?.firstName ?? peerName) est déjà en ligne", reportReason: .remoteEnded)
        case "failed": await teardown("La connexion a échoué", reportReason: .failed)
        case "ended": await teardown("Appel terminé", reportReason: .remoteEnded)
        default: break
        }
    }

    // MARK: Timers

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        guard let callId = call?.id else { return }
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, self.call?.id == callId, !Task.isCancelled else { return }
                if let row = try? await API.updateCall(callId, "heartbeat"), row.status != "accepted" {
                    self.call = row
                    await self.statusChanged(row)
                }
            }
        }
    }

    /// Accepted but the peers never reach each other (strict firewall, offline peer): fail cleanly.
    private func startConnectTimeout() {
        guard let callId = call?.id else { return }
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard let self, !Task.isCancelled, self.call?.id == callId, self.connectedAt == nil else { return }
            if case .ended = self.phase { return }
            _ = try? await API.updateCall(callId, "fail")
            await self.teardown("La connexion n'a pas pu être établie. Vérifiez votre réseau.", reportReason: .failed)
        }
    }

    private func startRingHaptics() {
        ringHapticsTask?.cancel()
        SoundCenter.shared.startRing()
        ringHapticsTask = Task {
            let gen = UINotificationFeedbackGenerator()
            while !Task.isCancelled {
                gen.notificationOccurred(.warning)
                try? await Task.sleep(for: .seconds(1.6))
            }
        }
    }

    private func stopRingHaptics() {
        SoundCenter.shared.stopRing()
        ringHapticsTask?.cancel()
        ringHapticsTask = nil
    }

    // MARK: Teardown

    private func resetState() {
        dismissTask?.cancel()
        iceRestartTask?.cancel(); iceRestartTask = nil
        iceRestartAttempts = 0
        connectedAt = nil
        muted = false
        speakerOn = false
        cameraOn = false
        cameraAvailable = true
        remoteCameraOn = true
        remoteMicOn = true
        localVideo = nil
        remoteVideo = nil
        notice = nil
        seenSignals = []
        pendingOffer = nil
        pendingCandidates = []
        iceServers = nil
        peer = nil
        peerName = ""
    }

    private func teardown(_ reason: String, reportReason: CXCallEndedReason?) async {
        guard let row = call else { return }
        if case .ended = phase { return }
        phase = .ended(reason)
        stopRingHaptics()
        ringTimeoutTask?.cancel()
        heartbeatTask?.cancel()
        reconnectTask?.cancel()
        iceRestartTask?.cancel(); iceRestartTask = nil
        signalTask?.cancel()
        signalTask = nil
        rtc?.close()
        rtc = nil
        localVideo = nil
        remoteVideo = nil
        if let ch = signalChannel { signalChannel = nil; await ch.unsubscribe() }
        if reportedToCallKit.contains(row.id) {
            if let reportReason { provider?.reportCall(with: row.id, endedAt: Date(), reason: reportReason) }
            reportedToCallKit.remove(row.id)
        } else {
            deactivateAudioManually()
        }
        if reportReason == .unanswered || reportReason == .failed { Haptics.error() }
        scheduleDismiss()
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        let id = call?.id
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard let self, !Task.isCancelled, self.call?.id == id else { return }
            self.dismissNow()
        }
    }

    private func dismissNow() {
        dismissTask?.cancel()
        call = nil
        phase = .ended("")
    }

    // MARK: Audio

    private func audioConfig(video: Bool) -> RTCAudioSessionConfiguration {
        let cfg = RTCAudioSessionConfiguration.webRTC()
        cfg.category = AVAudioSession.Category.playAndRecord.rawValue
        cfg.mode = (video ? AVAudioSession.Mode.videoChat : AVAudioSession.Mode.voiceChat).rawValue
        cfg.categoryOptions = video ? [.allowBluetooth, .defaultToSpeaker] : [.allowBluetooth]
        return cfg
    }

    private func configureAudio() {
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        defer { session.unlockForConfiguration() }
        do { try session.setConfiguration(audioConfig(video: isVideo)) }
        catch { print("[NovaMeet] audio config failed: \(error)") }
    }

    /// Used when CallKit is not available (simulator, China): NovaMeet activates the audio session itself.
    private func activateAudioManually() {
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        do { try session.setConfiguration(audioConfig(video: isVideo), active: true) }
        catch { print("[NovaMeet] audio activation failed: \(error)") }
        session.unlockForConfiguration()
        session.isAudioEnabled = true
        speakerOn = isVideo
        applySpeaker()
    }

    private func deactivateAudioManually() {
        let session = RTCAudioSession.sharedInstance()
        session.isAudioEnabled = false
        session.lockForConfiguration()
        try? session.setActive(false)
        session.unlockForConfiguration()
    }

    private func applySpeaker() {
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        defer { session.unlockForConfiguration() }
        try? session.overrideOutputAudioPort(speakerOn ? .speaker : .none)
    }

    // MARK: Permissions

    static func requestMic() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    static func requestCamera() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    // MARK: VoIP push (app in background or closed)

    /// Every VoIP push must be reported to CallKit right away, or iOS stops delivering them.
    func reportIncomingFromPush(callId: UUID, callerName: String, video: Bool, completion: @escaping () -> Void) {
        guard let provider else { completion(); return }
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: callerName)
        update.localizedCallerName = callerName
        update.hasVideo = video
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        let alreadyReported = reportedToCallKit.contains(callId)
        reportedToCallKit.insert(callId)
        provider.reportNewIncomingCall(with: callId, update: update) { [weak self] error in
            completion()
            guard let self else { return }
            Task { @MainActor in
                if error != nil && !alreadyReported { self.reportedToCallKit.remove(callId) }
                if self.call?.id == callId { return }
                guard let row = try? await API.call(callId), row.status == "ringing", self.call == nil else {
                    provider.reportCall(with: callId, endedAt: Date(), reason: .remoteEnded)
                    self.reportedToCallKit.remove(callId)
                    return
                }
                await self.presentIncoming(row, callerName: callerName)
            }
        }
    }

    private func reportIncomingToCallKit(_ row: CallRow, name: String, done: @escaping (Bool) -> Void) {
        guard let provider else { done(false); return }
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: name.isEmpty ? "NovaMeet" : name)
        update.localizedCallerName = name.isEmpty ? "NovaMeet" : name
        update.hasVideo = row.isVideo
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        reportedToCallKit.insert(row.id)
        provider.reportNewIncomingCall(with: row.id, update: update) { error in
            Task { @MainActor in
                if let error {
                    print("[NovaMeet] CallKit incoming failed: \(error)")
                    CallManager.shared.reportedToCallKit.remove(row.id)
                    CallManager.shared.startRingHaptics()
                    done(false)
                } else { done(true) }
            }
        }
    }
}

// MARK: - CXProviderDelegate (delivered on the main queue)

extension CallManager: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        _ = MainActor.assumeIsolated {
            Task { await self.hangUp(fromCallKit: true) }
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        MainActor.assumeIsolated {
            configureAudio()
            provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: Date())
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        MainActor.assumeIsolated {
            configureAudio()
            Task {
                await self.performAnswer(viaCallKit: true)
                action.fulfill()
            }
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        _ = MainActor.assumeIsolated {
            Task {
                await self.hangUp(fromCallKit: true)
                action.fulfill()
            }
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        MainActor.assumeIsolated {
            setMuted(action.isMuted)
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            let session = RTCAudioSession.sharedInstance()
            session.audioSessionDidActivate(audioSession)
            session.isAudioEnabled = true
            speakerOn = isVideo
            applySpeaker()
        }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            let session = RTCAudioSession.sharedInstance()
            session.audioSessionDidDeactivate(audioSession)
            session.isAudioEnabled = false
        }
    }
}
