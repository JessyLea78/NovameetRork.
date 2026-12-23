import Foundation
import AVFoundation
import Supabase
import WebRTC

// MARK: - Modèles backend (migrations 22 + 29)

nonisolated struct LiveRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let hostId: UUID
    let title: String
    let kind: String
    let status: String
    let commentsEnabled: Bool
    let maxViewers: Int
    let startedAt: Date
    let endedAt: Date?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, kind, status
        case hostId = "host_id"
        case commentsEnabled = "comments_enabled"
        case maxViewers = "max_viewers"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case createdAt = "created_at"
    }

    var isLive: Bool { status == "live" }
    var isCollective: Bool { kind == "collective" }
}

nonisolated struct LiveParticipantRow: Codable, Identifiable, Hashable, Sendable {
    let liveId: UUID
    let userId: UUID
    let role: String // host | cohost | viewer
    let status: String // invited | joined | left | removed | declined
    let commentsMuted: Bool
    let joinedAt: Date

    enum CodingKeys: String, CodingKey {
        case role, status
        case liveId = "live_id"
        case userId = "user_id"
        case commentsMuted = "comments_muted"
        case joinedAt = "joined_at"
    }

    var id: UUID { userId }
    var isBroadcaster: Bool { role == "host" || role == "cohost" }
    var isJoined: Bool { status == "joined" }
}

nonisolated struct LiveInvitationRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let liveId: UUID
    let role: String
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id, role
        case liveId = "live_id"
        case createdAt = "created_at"
    }
}

nonisolated struct LiveInvitationCreateParams: Encodable, Sendable {
    let live: UUID
    let user: UUID
    let role: String
    enum CodingKeys: String, CodingKey {
        case live = "p_live"
        case user = "p_user"
        case role = "p_role"
    }
}

nonisolated struct LiveInvitationResponseParams: Encodable, Sendable {
    let id: UUID
    let accept: Bool
    enum CodingKeys: String, CodingKey {
        case id = "p_id"
        case accept = "p_accept"
    }
}

nonisolated struct LiveCommentRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let liveId: UUID
    let userId: UUID
    let body: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body
        case liveId = "live_id"
        case userId = "user_id"
        case createdAt = "created_at"
    }
}

nonisolated struct LiveInvitationRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let liveId: UUID
    let inviterId: UUID
    let inviteeId: UUID
    let role: String
    let status: String
    let createdAt: Date
    let expiresAt: Date

    enum CodingKeys: String, CodingKey {
        case id, role, status
        case liveId = "live_id"
        case inviterId = "inviter_id"
        case inviteeId = "invitee_id"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
    }
}

nonisolated struct LiveInvitationParams: Encodable, Sendable {
    let live: UUID
    let user: UUID
    let role: String
    enum CodingKeys: String, CodingKey {
        case live = "p_live"
        case user = "p_user"
        case role = "p_role"
    }
}

nonisolated struct LiveInvitationResponseParams: Encodable, Sendable {
    let id: UUID
    let accept: Bool
    enum CodingKeys: String, CodingKey {
        case id = "p_id"
        case accept = "p_accept"
    }
}

nonisolated struct LiveInvitationPushBody: Encodable, Sendable {
    let liveInvitationId: String
    enum CodingKeys: String, CodingKey { case liveInvitationId = "live_invitation_id" }
}

nonisolated struct LiveCohostPushBody: Encodable, Sendable {
    let liveId: String
    enum CodingKeys: String, CodingKey { case liveId = "live_cohost_live_id" }
}

nonisolated struct LiveReactionRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let liveId: UUID
    let userId: UUID
    let emoji: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, emoji
        case liveId = "live_id"
        case userId = "user_id"
        case createdAt = "created_at"
    }
}

nonisolated struct LiveSignalRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let liveId: UUID
    let fromUserId: UUID
    let toUserId: UUID
    let kind: String
    let payload: SignalPayload
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, kind, payload
        case liveId = "live_id"
        case fromUserId = "from_user_id"
        case toUserId = "to_user_id"
        case createdAt = "created_at"
    }
}

nonisolated struct LiveSignalInsert: Encodable, Sendable {
    let liveId: UUID
    let toUserId: UUID
    let kind: String
    let payload: SignalPayload

    enum CodingKeys: String, CodingKey {
        case kind, payload
        case liveId = "live_id"
        case toUserId = "to_user_id"
    }
}

nonisolated struct LiveCommentInsert: Encodable, Sendable {
    let liveId: UUID
    let userId: UUID
    let body: String

    enum CodingKeys: String, CodingKey {
        case body
        case liveId = "live_id"
        case userId = "user_id"
    }
}

nonisolated struct LiveReactionInsert: Encodable, Sendable {
    let liveId: UUID
    let userId: UUID
    let emoji: String

    enum CodingKeys: String, CodingKey {
        case emoji
        case liveId = "live_id"
        case userId = "user_id"
    }
}

nonisolated struct LiveParticipantStatusUpdate: Encodable, Sendable {
    let status: String
}

nonisolated struct StartLiveParams: Encodable, Sendable {
    let title: String
    let kind: String
    let cohostIds: [UUID]

    enum CodingKeys: String, CodingKey {
        case title = "p_title"
        case kind = "p_kind"
        case cohostIds = "p_cohost_ids"
    }
}

nonisolated struct LiveIdParams: Encodable, Sendable {
    let live: UUID
    enum CodingKeys: String, CodingKey { case live = "p_live" }
}

nonisolated struct ModerateLiveParams: Encodable, Sendable {
    let live: UUID
    let user: UUID
    let action: String

    enum CodingKeys: String, CodingKey {
        case live = "p_live"
        case user = "p_user"
        case action = "p_action"
    }
}

extension API {
    // MARK: LIVE (migration 22)

    static func startLive(title: String, kind: String, cohostIds: [UUID]) async throws -> LiveRow {
        guard cohostIds.count <= 6, Set(cohostIds).count == cohostIds.count else {
            throw NovaError("Un LIVE peut accueillir jusqu’à 7 diffuseurs au total, hôte compris.")
        }
        return try await db.rpc("start_live", params: StartLiveParams(title: title, kind: kind, cohostIds: cohostIds))
            .execute().value
    }

    static func joinLive(_ id: UUID) async throws -> LiveRow {
        try await db.rpc("join_live", params: LiveIdParams(live: id)).execute().value
    }

    static func endLive(_ id: UUID) async throws {
        try await db.rpc("end_live", params: LiveIdParams(live: id)).execute()
    }

    static func leaveLive(_ id: UUID) async throws {
        try await db.rpc("leave_live", params: LiveIdParams(live: id)).execute()
    }

    static func moderateLive(_ id: UUID, user: UUID, action: String) async throws {
        try await db.rpc("moderate_live", params: ModerateLiveParams(live: id, user: user, action: action)).execute()
    }

    static func live(_ id: UUID) async throws -> LiveRow? {
        let rows: [LiveRow] = try await db.from("lives").select().eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    static func runningLives() async throws -> [LiveRow] {
        try await db.from("lives").select().eq("status", value: "live")
            .order("started_at", ascending: false).limit(50).execute().value
    }

    static func liveParticipants(_ id: UUID) async throws -> [LiveParticipantRow] {
        try await db.from("live_participants").select().eq("live_id", value: id.uuidString)
            .order("joined_at", ascending: true).execute().value
    }

    static func myLiveInvitations() async throws -> [LiveParticipantRow] {
        let me = try me()
        return try await db.from("live_participants").select()
            .eq("user_id", value: me.uuidString).eq("role", value: "cohost").eq("status", value: "invited")
            .execute().value
    }

    /// Pending guest/commentator invites (migration 44). Accepting is an explicit user action;
    /// merely opening the notification never joins or starts media.
    static func pendingLiveInvitations() async throws -> [LiveInvitationRow] {
        let me = try me()
        return try await db.from("live_invitations")
            .select("id,live_id,inviter_id,invitee_id,role,status,created_at,expires_at")
            .eq("invitee_id", value: me.uuidString).eq("status", value: "pending")
            .order("created_at", ascending: false).limit(20).execute().value
    }

    @discardableResult
    static func inviteToLive(_ live: UUID, user: UUID, role: String) async throws -> LiveInvitationRow {
        guard role == "viewer" || role == "cohost" else { throw NovaError("Rôle d’invitation LIVE invalide.") }
        let invitation: LiveInvitationRow = try await db.rpc(
            "invite_to_live", params: LiveInvitationParams(live: live, user: user, role: role)
        ).execute().value
        notifyLiveInvitationPush(invitation.id)
        return invitation
    }

    @discardableResult
    static func respondToLiveInvitation(_ id: UUID, accept: Bool) async throws -> LiveInvitationRow {
        try await db.rpc("respond_live_invitation", params: LiveInvitationResponseParams(id: id, accept: accept))
            .execute().value
    }

    private static func notifyLiveInvitationPush(_ id: UUID) {
        Task.detached {
            _ = try? await Supa.client.functions.invoke(
                "push", options: FunctionInvokeOptions(method: .post, body: LiveInvitationPushBody(liveInvitationId: id.uuidString.lowercased()))
            )
        }
    }

    static func notifyLiveCohostInvitations(_ live: UUID) {
        Task.detached {
            _ = try? await Supa.client.functions.invoke(
                "push", options: FunctionInvokeOptions(method: .post, body: LiveCohostPushBody(liveId: live.uuidString.lowercased()))
            )
        }
    }

    /// Accepter (joined) ou refuser (declined) une invitation co-hôte — la garde serveur
    /// (migration 29) n'autorise que ces transitions pour soi-même.
    static func answerCohostInvitation(_ live: UUID, accept: Bool) async throws {
        let me = try me()
        try await db.from("live_participants")
            .update(LiveParticipantStatusUpdate(status: accept ? "joined" : "declined"))
            .eq("live_id", value: live.uuidString).eq("user_id", value: me.uuidString).execute()
    }

    /// Invitations directes reçues pendant un LIVE (spectateur ou co-animateur).
    static func pendingLiveInvitations() async throws -> [LiveInvitationRow] {
        let me = try me()
        return try await db.from("live_invitations")
            .select("id,live_id,role,created_at")
            .eq("invitee_id", value: me.uuidString)
            .eq("status", value: "pending")
            .gt("expires_at", value: iso(Date()))
            .order("created_at", ascending: false)
            .limit(30).execute().value
    }

    static func inviteToLive(_ live: UUID, user: UUID, role: String = "viewer") async throws {
        try await db.rpc("invite_to_live", params: LiveInvitationCreateParams(live: live, user: user, role: role)).execute()
    }

    static func respondToLiveInvitation(_ id: UUID, accept: Bool) async throws {
        try await db.rpc("respond_live_invitation", params: LiveInvitationResponseParams(id: id, accept: accept)).execute()
    }

    static func liveComments(_ id: UUID, limit: Int = 100) async throws -> [LiveCommentRow] {
        try await db.from("live_comments").select().eq("live_id", value: id.uuidString)
            .order("created_at", ascending: true).limit(limit).execute().value
    }

    static func postLiveComment(_ id: UUID, body: String) async throws {
        let me = try me()
        try await db.from("live_comments")
            .insert(LiveCommentInsert(liveId: id, userId: me, body: body)).execute()
    }

    static func postLiveReaction(_ id: UUID, emoji: String) async throws {
        let me = try me()
        try await db.from("live_reactions")
            .insert(LiveReactionInsert(liveId: id, userId: me, emoji: emoji)).execute()
    }

    static func liveSignals(_ id: UUID) async throws -> [LiveSignalRow] {
        try await db.from("live_signals").select().eq("live_id", value: id.uuidString)
            .order("created_at", ascending: true).execute().value
    }

    static func sendLiveSignal(_ id: UUID, to: UUID, kind: String, payload: SignalPayload) async throws {
        try await db.from("live_signals")
            .insert(LiveSignalInsert(liveId: id, toUserId: to, kind: kind, payload: payload)).execute()
    }
}

/// Message français pour les erreurs des RPC LIVE.
func friendlyLiveMessage(_ error: Error) -> String {
    let lower = String(describing: error).lowercased()
    if lower.contains("live_adults_only") { return "Le LIVE est réservé aux personnes de 18 ans et plus." }
    if lower.contains("birth_date_locked") { return "Votre date de naissance est déjà enregistrée. Pour la corriger, envoyez une demande de correction." }
    if lower.contains("birth_date_invalid") { return "Cette date de naissance n'est pas valide." }
    if lower.contains("duplicate key") && lower.contains("birth_date_corrections") { return "Une demande de correction est déjà en cours d'examen." }
    if lower.contains("live_not_enabled") { return "Le LIVE est momentanément désactivé sur NovaMeet." }
    if lower.contains("already_live") { return "Vous êtes déjà en LIVE. Terminez ce LIVE avant d'en lancer un autre." }
    if lower.contains("editorial_cannot_go_live") { return "Ce profil ne peut pas passer en LIVE." }
    if lower.contains("invalid_cohost") { return "Un co-animateur choisi est invalide." }
    if lower.contains("too_many_cohosts") { return "Six co-animateurs maximum, soit sept diffuseurs avec l’hôte." }
    if lower.contains("live_full") || lower.contains("live_not_live") { return "Ce LIVE est complet ou déjà terminé." }
    if lower.contains("banned_from_live") { return "Vous ne pouvez plus rejoindre ce LIVE." }
    if lower.contains("removed_from_live") { return "L'hôte vous a exclu de ce LIVE." }
    if lower.contains("cohost_declined") { return "Vous aviez refusé l'invitation de co-animateur pour ce LIVE." }
    if lower.contains("invitee_not_eligible") { return "Cette personne ne peut pas encore rejoindre ce LIVE." }
    if lower.contains("already_invited") { return "Une invitation est déjà en attente pour cette personne." }
    if lower.contains("already_participant") { return "Cette personne participe déjà à ce LIVE." }
    if lower.contains("too_many_invitations") { return "Trop d'invitations envoyées pour ce LIVE. Réessayez plus tard." }
    if lower.contains("invitation_expired") { return "Cette invitation a expiré." }
    if lower.contains("invitation_not_pending") { return "Cette invitation a déjà reçu une réponse." }
    if lower.contains("too many lives") { return "Trop de LIVE récents. Patientez avant d'en relancer un." }
    return friendlyMessage(error)
}

// MARK: - Peer WebRTC d'un LIVE (un par correspondant)

/// Une connexion WebRTC vers un autre participant du LIVE. Même fabrique et mêmes
/// serveurs ICE (STUN/TURN Rork) que les appels 1:1 de `Calls/` — repris sans les modifier.
/// Différence : `publish` ajoute les pistes locales, et l'émetteur vidéo expose
/// `applyVideoQuality` (qualité adaptative) + redémarrage ICE.
nonisolated final class LivePeer: NSObject, @unchecked Sendable {
    struct Events {
        var onCandidate: @MainActor (SignalPayload) -> Void = { _ in }
        var onRemoteVideo: @MainActor (RTCVideoTrack) -> Void = { _ in }
        var onControl: @MainActor ([String: Bool]) -> Void = { _ in }
        var onControlOpen: @MainActor () -> Void = {}
        var onIceState: @MainActor (RTCIceConnectionState) -> Void = { _ in }
        var onNegotiationNeeded: @MainActor () -> Void = {}
    }

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(),
                                        decoderFactory: RTCDefaultVideoDecoderFactory())
    }()

    static func makeVideoSource() -> RTCVideoSource { factory.videoSource() }
    static func makeAudioTrack() -> RTCAudioTrack {
        let source = factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        return factory.audioTrack(with: source, trackId: "live-audio")
    }
    static func makeVideoTrack(source: RTCVideoSource) -> RTCVideoTrack {
        factory.videoTrack(with: source, trackId: "live-video")
    }

    let remoteUserId: UUID
    let publishes: Bool
    private let peer: RTCPeerConnection
    private let events: Events
    private var control: RTCDataChannel?
    private var videoSender: RTCRtpSender?
    private(set) var localAudio: RTCAudioTrack?
    private(set) var localVideo: RTCVideoTrack?
    private var remoteDescriptionSet = false
    private var pendingCandidates: [RTCIceCandidate] = []

    init?(iceServers: [IceServersResponse.Server], remoteUserId: UUID, publishes: Bool,
          videoSource: RTCVideoSource?, events: Events) {
        let config = RTCConfiguration()
        config.iceServers = iceServers.map {
            RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential)
        }
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil,
                                              optionalConstraints: ["DtlsSrtpKeyAgreement": kRTCMediaConstraintsValueTrue])
        guard let pc = LivePeer.factory.peerConnection(with: config, constraints: constraints, delegate: nil) else { return nil }
        self.peer = pc
        self.events = events
        self.remoteUserId = remoteUserId
        self.publishes = publishes
        super.init()
        pc.delegate = self
        if publishes {
            let audio = Self.makeAudioTrack()
            _ = pc.add(audio, streamIds: ["nova-live"])
            localAudio = audio
            if let videoSource {
                let track = Self.makeVideoTrack(source: videoSource)
                videoSender = pc.add(track, streamIds: ["nova-live"])
                localVideo = track
            }
        }
        let dc = RTCDataChannelConfiguration()
        dc.isNegotiated = true
        dc.channelId = 0
        control = pc.dataChannel(forLabel: "ctl", configuration: dc)
        control?.delegate = self
    }

    /// Qualité adaptative : moins de débit quand le nombre de spectateurs monte,
    /// pour que l'hôte tienne la diffusion vers tout le monde.
    func applyVideoQuality(maxBitrateBps: Int, maxFramerate: Int) {
        guard let sender = videoSender else { return }
        let params = sender.parameters
        params.degradationPreference = NSNumber(value: RTCDegradationPreference.balanced.rawValue)
        for enc in params.encodings {
            enc.maxBitrateBps = NSNumber(value: maxBitrateBps)
            enc.minBitrateBps = NSNumber(value: 120_000)
            enc.maxFramerate = NSNumber(value: maxFramerate)
            enc.networkPriority = .high
        }
        sender.parameters = params
    }

    func setMicEnabled(_ on: Bool) {
        localAudio?.isEnabled = on
        sendControl(["mic": on])
    }

    func setCameraEnabled(_ on: Bool) {
        localVideo?.isEnabled = on
        sendControl(["cam": on])
    }

    func sendControl(_ state: [String: Bool]) {
        guard let control, control.readyState == .open,
              let data = try? JSONSerialization.data(withJSONObject: state) else { return }
        control.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    private var offerConstraints: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: [
            kRTCMediaConstraintsOfferToReceiveAudio: kRTCMediaConstraintsValueTrue,
            kRTCMediaConstraintsOfferToReceiveVideo: kRTCMediaConstraintsValueTrue,
        ], optionalConstraints: nil)
    }

    func makeOffer() async throws -> String {
        let sdp = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            peer.offer(for: offerConstraints) { sdp, error in
                if let sdp { cont.resume(returning: sdp) }
                else { cont.resume(throwing: error ?? NovaError("Offre WebRTC impossible.")) }
            }
        }
        try await setLocal(sdp)
        return sdp.sdp
    }

    func makeAnswer() async throws -> String {
        let sdp = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            peer.answer(for: offerConstraints) { sdp, error in
                if let sdp { cont.resume(returning: sdp) }
                else { cont.resume(throwing: error ?? NovaError("Réponse WebRTC impossible.")) }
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
            if let error { print("[NovaMeet Live] addIceCandidate failed: \(error)") }
        }
    }

    private func findRemoteVideo() {
        if let track = peer.transceivers.first(where: { $0.mediaType == .video })?.receiver.track as? RTCVideoTrack {
            let cb = events.onRemoteVideo
            Task { @MainActor in cb(track) }
        }
    }

    /// Redémarrage ICE : libwebrtc négocie à nouveau (peerConnectionShouldNegotiate).
    func restartIce() { peer.restartIce() }

    /// Aucune offre/réponse en cours : une nouvelle offre peut partir sans conflit.
    var isStable: Bool { peer.signalingState == .stable }
    /// Connexion média établie (sert à n'interroger les signaux que si nécessaire).
    var isConnected: Bool { peer.iceConnectionState == .connected || peer.iceConnectionState == .completed }

    func close() {
        control?.close()
        peer.close()
    }
}

extension LivePeer: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        let cb = events.onIceState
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

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        let cb = events.onNegotiationNeeded
        Task { @MainActor in cb() }
    }
}

extension LivePeer: RTCDataChannelDelegate {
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

// MARK: - Moteur du LIVE

/// Diffusion mesh gratuite : l'hôte et les co-hôtes publient, chaque diffuseur envoie
/// vers chaque spectateur (max 20, contrainte serveur) et vers les autres diffuseurs.
/// La signalisation passe par la table `live_signals` + Realtime. Rien n'est simulé :
/// les compteurs, commentaires et réactions viennent des tables du backend.
@Observable
final class LiveEngine {
    enum Phase: Equatable {
        case connecting
        case live
        case ended(String)
        case failed(String)
    }

    static let allReactions = ["❤️", "🔥", "👏", "😂", "😮", "😍", "💯", "🙌"]

    private(set) var phase: Phase = .connecting
    private(set) var live: LiveRow?
    private(set) var participants: [LiveParticipantRow] = []
    private(set) var profiles: [UUID: Profile] = [:]
    private(set) var comments: [LiveCommentRow] = []
    private(set) var floatingReactions: [(id: UUID, emoji: String)] = []
    private(set) var notice: String?

    // Média local (diffuseurs uniquement)
    private(set) var micOn = true
    private(set) var cameraOn = false
    private(set) var micDenied = false
    private(set) var cameraDenied = false
    private(set) var cameraUnavailable = false
    private(set) var localVideoTrack: RTCVideoTrack?
    private(set) var remoteVideoTracks: [UUID: RTCVideoTrack] = [:]
    private(set) var remoteMediaState: [UUID: (mic: Bool, cam: Bool)] = [:]
    private(set) var reconnectingPeers = Set<UUID>()

    var myId: UUID?
    var myParticipant: LiveParticipantRow? {
        guard let myId else { return nil }
        return participants.first { $0.userId == myId }
    }
    var myRole: String { myParticipant?.role ?? "" }
    var isBroadcaster: Bool { myParticipant?.isBroadcaster ?? false }
    var isHost: Bool { myRole == "host" }
    /// Compteur réel : spectateurs présents (joined) dans la table des participants.
    var viewerCount: Int { participants.filter { $0.role == "viewer" && $0.isJoined }.count }
    var activeBroadcasters: [LiveParticipantRow] {
        participants.filter { $0.isBroadcaster && $0.isJoined }
    }
    var myCommentsMuted: Bool {
        guard let p = myParticipant else { return false }
        return p.commentsMuted && p.role == "viewer"
    }
    var canSwitchCamera: Bool { isBroadcaster && cameraOn && Self.hasMultipleCameras }

    // Internes
    private var iceServers: [IceServersResponse.Server] = []
    private var peers: [UUID: LivePeer] = [:]
    private var seenSignals = Set<UUID>()
    /// Pairs auxquels une offre initiale a déjà été envoyée (évite les offres en rafale).
    private var offered = Set<UUID>()
    /// Signaux plus anciens que mon entrée dans ce LIVE : ignorés (anciennes sessions).
    private var signalsSince: Date?
    private var pollTask: Task<Void, Never>?
    private var disconnectedSince: [UUID: Date] = [:]
    private var seenReactions = Set<UUID>()
    private var videoSource: RTCVideoSource?
    private var capturer: CameraCapturer?
    /// Filtre en direct (beauté, maquillage, effets) appliqué aux images envoyées.
    var look = FilterLook() { didSet { capturer?.setLook(look) } }
    private var frontCamera = true
    private var channels: [RealtimeChannelV2] = []
    private var tasks: [Task<Void, Never>] = []
    private var stopped = false
    private var startedLiveId: UUID?

    deinit {
        let peers = peers
        let channels = channels
        Task { @MainActor in
            for p in peers.values { p.close() }
            for ch in channels { await ch.unsubscribe() }
        }
    }

    // MARK: Démarrage

    func start(liveId: UUID) async {
        guard startedLiveId != liveId else { return }
        startedLiveId = liveId
        stopped = false
        do {
            myId = try API.me()
        } catch {
            phase = .failed(friendlyMessage(error))
            return
        }
        do {
            live = try await API.joinLive(liveId)
        } catch {
            phase = .failed(friendlyLiveMessage(error))
            return
        }
        guard let live else { return }
        if !live.isLive {
            phase = .ended("Ce LIVE est terminé.")
            return
        }
        do {
            iceServers = try await API.iceServers()
        } catch {
            // Repli gratuit : STUN public (connexion directe). Le relais TURN reste indisponible,
            // certains réseaux très fermés pourront alors ne pas recevoir la vidéo.
            iceServers = Self.fallbackIceServers
            notice = "Relais vidéo indisponible : connexion directe utilisée, la vidéo peut être limitée sur certains réseaux."
        }
        await refreshParticipants()
        if let mine = myParticipant {
            signalsSince = mine.joinedAt.addingTimeInterval(-3)
        }
        await loadProfiles(for: participants.map(\.userId))
        await refreshComments(initial: true)
        if isBroadcaster {
            await setupLocalMedia()
        }
        activateAudio()
        subscribeRealtime(liveId: liveId)
        await pullSignals(liveId)
        refreshPeers()
        if phase == .connecting { phase = .live }
        applyQualities()
        startSignalPolling(liveId)
    }

    static var fallbackIceServers: [IceServersResponse.Server] {
        let json = #"[{"urls":["stun:stun.l.google.com:19302","stun:stun1.l.google.com:19302"]}]"#
        return (try? JSONDecoder().decode([IceServersResponse.Server].self, from: Data(json.utf8))) ?? []
    }

    /// Filet de sécurité : le temps réel peut manquer un signal (canal pas encore abonné,
    /// réseau instable). Tant qu'un pair n'est pas connecté, on relit les signaux toutes les
    /// 3 s ; une fois tout connecté, une relecture lente (15 s) suffit (batterie).
    private func startSignalPolling(_ liveId: UUID) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                let pending = self?.needsFastPolling ?? false
                try? await Task.sleep(for: .seconds(pending ? 3 : 15))
                guard let self, !self.stopped, !Task.isCancelled else { return }
                await self.pullSignals(liveId)
                if pending { await self.refreshParticipants(); self.refreshPeers() }
                self.checkStalledPeers()
            }
        }
    }

    private var needsFastPolling: Bool {
        guard let myId else { return false }
        let expected = participants.filter { $0.isJoined && $0.userId != myId && (isBroadcaster || $0.isBroadcaster) }
        return expected.contains { peers[$0.userId]?.isConnected != true }
    }

    /// Coupure persistante (> 12 s) : la connexion est reconstruite entièrement.
    private func checkStalledPeers() {
        let now = Date()
        for (uid, since) in disconnectedSince where now.timeIntervalSince(since) > 12 {
            disconnectedSince[uid] = nil
            rebuildPeer(uid)
        }
    }

    private func rebuildPeer(_ uid: UUID) {
        guard !stopped, let p = participants.first(where: { $0.userId == uid && $0.isJoined }) else { return }
        peers[uid]?.close()
        peers[uid] = nil
        remoteVideoTracks[uid] = nil
        offered.remove(uid)
        createPeer(for: p)
        if shouldOffer(to: p) { offer(to: uid) }
    }

    /// Caméra + micro réels pour hôte/co-hôte. États refusés distincts ; le simulateur
    /// n'a pas de caméra : `cameraUnavailable` affiche un état propre, l'audio continue.
    private func setupLocalMedia() async {
        micOn = await Self.requestMic()
        micDenied = !micOn
        let camGranted = await Self.requestCamera()
        cameraDenied = !camGranted
        let source = LivePeer.makeVideoSource()
        videoSource = source
        capturer = CameraCapturer(source: source)
        localVideoTrack = LivePeer.makeVideoTrack(source: source)
        localVideoTrack?.isEnabled = false
        if camGranted {
            if startCapturer(front: frontCamera) {
                cameraOn = true
                localVideoTrack?.isEnabled = true
            } else {
                cameraUnavailable = true
                notice = "Caméra indisponible sur cet appareil : vous diffusez en audio seulement."
            }
        }
    }

    @discardableResult
    private func startCapturer(front: Bool) -> Bool {
        guard let capturer, let device = Self.device(front: front) else { return false }
        guard capturer.start(device: device) else { return false }
        frontCamera = device.position != .back
        return true
    }

    private static func device(front: Bool) -> AVCaptureDevice? {
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                                       mediaType: .video, position: .unspecified)
        let devices = session.devices
        return devices.first { $0.position == (front ? .front : .back) } ?? devices.first
    }

    static let hasMultipleCameras: Bool =
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified)
            .devices.count > 1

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

    // MARK: Realtime

    private func subscribeRealtime(liveId: UUID) {
        let id = liveId.uuidString.lowercased()
        func makeChannel(_ name: String, table: String, tableLabel: String) {
            let ch = API.db.channel(name)
            let inserts = ch.postgresChange(InsertAction.self, schema: "public", table: table, filter: "live_id=eq.\(id)")
            let updates = ch.postgresChange(UpdateAction.self, schema: "public", table: table, filter: "live_id=eq.\(id)")
            let deletes = ch.postgresChange(DeleteAction.self, schema: "public", table: table, filter: "live_id=eq.\(id)")
            channels.append(ch)
            Task { try? await ch.subscribeWithError() }
            switch table {
            case "live_signals":
                tasks.append(Task { [weak self] in
                    for await _ in inserts {
                        guard let self else { return }
                        await self.pullSignals(liveId)
                    }
                })
            case "live_comments":
                tasks.append(Task { [weak self] in
                    for await _ in inserts {
                        guard let self else { return }
                        await self.refreshComments(initial: false)
                    }
                })
            case "live_reactions":
                tasks.append(Task { [weak self] in
                    for await _ in inserts {
                        guard let self else { return }
                        await self.refreshReactions(liveId)
                    }
                })
            case "live_participants", "lives":
                tasks.append(Task { [weak self] in
                    for await _ in inserts {
                        guard let self else { return }
                        await self.participantsChanged(liveId)
                    }
                })
                tasks.append(Task { [weak self] in
                    for await _ in updates {
                        guard let self else { return }
                        await self.participantsChanged(liveId)
                    }
                })
            default:
                _ = tableLabel
                tasks.append(Task { [weak self] in
                    for await _ in deletes {
                        guard let self else { return }
                        await self.participantsChanged(liveId)
                    }
                })
            }
        }
        makeChannel("live-signals-\(id)-\(UUID().uuidString.prefix(6))", table: "live_signals", tableLabel: "signaux")
        makeChannel("live-participants-\(id)-\(UUID().uuidString.prefix(6))", table: "live_participants", tableLabel: "participants")
        makeChannel("live-comments-\(id)-\(UUID().uuidString.prefix(6))", table: "live_comments", tableLabel: "commentaires")
        makeChannel("live-reactions-\(id)-\(UUID().uuidString.prefix(6))", table: "live_reactions", tableLabel: "réactions")
        // Le LIVE lui-même (fin par l'hôte, bascule commentaires) : suivi par id.
        let liveCh = API.db.channel("live-room-\(id)-\(UUID().uuidString.prefix(6))")
        let liveUpdates = liveCh.postgresChange(UpdateAction.self, schema: "public", table: "lives", filter: "id=eq.\(id)")
        channels.append(liveCh)
        Task { try? await liveCh.subscribeWithError() }
        tasks.append(Task { [weak self] in
            for await _ in liveUpdates {
                guard let self, let row = try? await API.live(liveId) else { return }
                self.live = row
                if !row.isLive { await self.finish(reason: "Ce LIVE est terminé.") }
            }
        })
    }

    private func participantsChanged(_ liveId: UUID) async {
        await refreshParticipants()
        await loadProfiles(for: participants.map(\.userId))
        // Exclu ou banni par l'hôte : ma ligne passe en removed côté serveur.
        if let mine = myParticipant, mine.status == "removed" {
            await finish(reason: "L'hôte vous a exclu de ce LIVE.")
            return
        }
        if let row = try? await API.live(liveId) {
            live = row
            if !row.isLive {
                await finish(reason: "Ce LIVE est terminé.")
                return
            }
        }
        refreshPeers()
        applyQualities()
    }

    private func refreshParticipants() async {
        guard let live else { return }
        if let rows = try? await API.liveParticipants(live.id) {
            participants = rows
            // Ferme les connexions des partants.
            let joined = Set(rows.filter(\.isJoined).map(\.userId))
            for (uid, peer) in peers where !joined.contains(uid) {
                peer.close()
                peers[uid] = nil
                remoteVideoTracks[uid] = nil
                remoteMediaState[uid] = nil
                reconnectingPeers.remove(uid)
                offered.remove(uid)
                disconnectedSince[uid] = nil
            }
            // Un spectateur n'envoie aucune vidéo : jamais d'écran noir à son nom.
            let broadcasters = Set(rows.filter { $0.isBroadcaster && $0.isJoined }.map(\.userId))
            for uid in remoteVideoTracks.keys where !broadcasters.contains(uid) {
                remoteVideoTracks[uid] = nil
            }
        }
    }

    private func loadProfiles(for ids: [UUID]) async {
        let missing = ids.filter { profiles[$0] == nil }
        guard !missing.isEmpty, let loaded = try? await API.profiles(ids: missing) else { return }
        for p in loaded { profiles[p.id] = p }
    }

    private func refreshComments(initial: Bool) async {
        guard let live else { return }
        if let rows = try? await API.liveComments(live.id) {
            comments = rows
            if !initial {
                await loadProfiles(for: rows.map(\.userId))
            }
        }
    }

    private func refreshReactions(_ liveId: UUID) async {
        // Relecture des réactions récentes : les nouvelles apparaissent en flottant.
        guard let rows = try? await API.db.from("live_reactions").select().eq("live_id", value: liveId.uuidString)
            .order("created_at", ascending: false).limit(30).execute().value as [LiveReactionRow] else { return }
        for r in rows.reversed() where !seenReactions.contains(r.id) {
            seenReactions.insert(r.id)
            if r.userId == myId { continue }
            let item = (id: r.id, emoji: r.emoji)
            floatingReactions.append(item)
            let rid = r.id
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.floatingReactions.removeAll { $0.id == rid }
            }
        }
    }

    // MARK: Peers (mesh)

    /// Qui ouvre la connexion : un diffuseur offre toujours à un spectateur ;
    /// entre deux diffuseurs, le plus petit UUID offre (pas de glare des deux côtés).
    func shouldOffer(to other: LiveParticipantRow) -> Bool {
        guard let myId else { return false }
        if isBroadcaster && !other.isBroadcaster { return true }
        if isBroadcaster && other.isBroadcaster {
            return myId.uuidString.lowercased() < other.userId.uuidString.lowercased()
        }
        return false
    }

    private func refreshPeers() {
        guard !iceServers.isEmpty, let myId else { return }
        for p in participants where p.isJoined && p.userId != myId {
            guard isBroadcaster || p.isBroadcaster else { continue }
            if peers[p.userId] == nil {
                createPeer(for: p)
            }
            if shouldOffer(to: p), peers[p.userId] != nil, !offered.contains(p.userId) {
                offer(to: p.userId)
            }
        }
    }

    private func createPeer(for other: LiveParticipantRow) {
        guard peers[other.userId] == nil else { return }
        var events = LivePeer.Events()
        let uid = other.userId
        events.onCandidate = { [weak self] payload in
            guard let self, let liveId = self.live?.id else { return }
            Task { try? await API.sendLiveSignal(liveId, to: uid, kind: "candidate", payload: payload) }
        }
        events.onRemoteVideo = { [weak self] track in
            // Seuls hôte et co-animateurs diffusent : le récepteur vidéo d'un spectateur est vide.
            guard let self, self.participants.contains(where: { $0.userId == uid && $0.isBroadcaster }) else { return }
            self.remoteVideoTracks[uid] = track
        }
        events.onControl = { [weak self] state in
            guard let self else { return }
            var current = self.remoteMediaState[uid] ?? (mic: true, cam: true)
            if let mic = state["mic"] { current.mic = mic }
            if let cam = state["cam"] { current.cam = cam }
            self.remoteMediaState[uid] = current
        }
        events.onControlOpen = { [weak self] in
            guard let self else { return }
            self.peers[uid]?.sendControl(["mic": self.micOn, "cam": self.cameraOn])
        }
        events.onIceState = { [weak self] state in self?.iceStateChanged(state, peerId: uid) }
        events.onNegotiationNeeded = { [weak self] in
            // Renégociation (redémarrage ICE) seulement après l'offre initiale, jamais en doublon.
            guard let self, self.offered.contains(uid),
                  let p = self.participants.first(where: { $0.userId == uid }) else { return }
            if self.shouldOffer(to: p) { self.offer(to: uid, force: true) }
        }
        guard let peer = LivePeer(iceServers: iceServers, remoteUserId: uid, publishes: isBroadcaster,
                                  videoSource: isBroadcaster ? videoSource : nil, events: events) else {
            print("[NovaMeet Live] peer creation failed for \(uid)")
            return
        }
        peers[uid] = peer
        if isBroadcaster {
            peer.setMicEnabled(micOn)
            peer.setCameraEnabled(cameraOn)
            peer.applyVideoQuality(maxBitrateBps: qualityBitrate, maxFramerate: qualityFramerate)
        }
    }

    private var qualityBitrate: Int {
        switch viewerCount {
        case ..<6: return 3_500_000
        case ..<13: return 1_800_000
        default: return 900_000
        }
    }

    private var qualityFramerate: Int {
        switch viewerCount {
        case ..<6: return 30
        case ..<13: return 24
        default: return 20
        }
    }

    private func applyQualities() {
        for peer in peers.values {
            peer.applyVideoQuality(maxBitrateBps: qualityBitrate, maxFramerate: qualityFramerate)
        }
    }

    private func offer(to uid: UUID, force: Bool = false) {
        guard let live, let peer = peers[uid] else { return }
        // Une offre déjà en attente de réponse : pas de seconde offre concurrente.
        guard peer.isStable else { return }
        if !force && offered.contains(uid) { return }
        offered.insert(uid)
        let task = Task { [weak self] in
            do {
                let sdp = try await peer.makeOffer()
                guard let self, !Task.isCancelled, self.live?.id == live.id else { return }
                try await API.sendLiveSignal(live.id, to: uid, kind: "offer", payload: SignalPayload(sdp: sdp))
            } catch {
                print("[NovaMeet Live] offer failed: \(error)")
            }
        }
        tasks.append(task)
    }

    private func iceStateChanged(_ state: RTCIceConnectionState, peerId: UUID) {
        guard peers[peerId] != nil, !stopped else { return }
        switch state {
        case .connected, .completed:
            reconnectingPeers.remove(peerId)
            disconnectedSince[peerId] = nil
        case .disconnected:
            reconnectingPeers.insert(peerId)
            if disconnectedSince[peerId] == nil { disconnectedSince[peerId] = Date() }
            // Nouvelle tentative ICE après quelques secondes si la coupure persiste.
            tasks.append(Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard let self, !Task.isCancelled, self.reconnectingPeers.contains(peerId) else { return }
                self.peers[peerId]?.restartIce()
            })
        case .failed:
            reconnectingPeers.insert(peerId)
            if disconnectedSince[peerId] == nil { disconnectedSince[peerId] = Date() }
            peers[peerId]?.restartIce()
        default:
            break
        }
    }

    // MARK: Signalisation entrante

    private func pullSignals(_ liveId: UUID) async {
        guard let rows = try? await API.liveSignals(liveId) else { return }
        for s in rows { await processSignal(s) }
    }

    private func processSignal(_ s: LiveSignalRow) async {
        guard s.fromUserId != myId, s.toUserId == myId, !seenSignals.contains(s.id) else { return }
        if let since = signalsSince, s.createdAt < since {
            seenSignals.insert(s.id) // ancienne session : ignoré définitivement
            return
        }
        // L'expéditeur n'est pas encore dans ma liste (je viens d'arriver) : on relit les
        // participants une fois ; sinon le signal reste non lu et sera repris au prochain cycle.
        var other = participants.first(where: { $0.userId == s.fromUserId && $0.isJoined })
        if other == nil {
            await refreshParticipants()
            await loadProfiles(for: participants.map(\.userId))
            other = participants.first(where: { $0.userId == s.fromUserId && $0.isJoined })
        }
        guard let other else { return }
        seenSignals.insert(s.id)
        if peers[s.fromUserId] == nil {
            guard isBroadcaster || other.isBroadcaster else { return }
            createPeer(for: other)
        }
        guard var peer = peers[s.fromUserId] else { return }
        switch s.kind {
        case "offer":
            guard let sdp = s.payload.sdp else { return }
            // Nouvelle offre alors qu'un échange est bloqué : on repart d'une connexion propre.
            if !peer.isStable {
                peers[s.fromUserId]?.close()
                peers[s.fromUserId] = nil
                remoteVideoTracks[s.fromUserId] = nil
                createPeer(for: other)
                guard let fresh = peers[s.fromUserId] else { return }
                peer = fresh
            }
            do {
                try await peer.setRemote(sdp: sdp, isOffer: true)
                let answer = try await peer.makeAnswer()
                if let liveId = live?.id {
                    try? await API.sendLiveSignal(liveId, to: s.fromUserId, kind: "answer", payload: SignalPayload(sdp: answer))
                }
            } catch {
                print("[NovaMeet Live] answer failed: \(error)")
            }
        case "answer":
            guard let sdp = s.payload.sdp, !peer.isStable else { return } // réponse en double ignorée
            try? await peer.setRemote(sdp: sdp, isOffer: false)
        case "candidate":
            peer.addRemoteCandidate(s.payload)
        default:
            break
        }
    }

    // MARK: Contrôles diffuseur

    func toggleMic() {
        guard isBroadcaster else { return }
        micOn.toggle()
        micDenied = false
        for peer in peers.values { peer.setMicEnabled(micOn) }
        Haptics.soft()
    }

    func toggleCamera() {
        guard isBroadcaster else { return }
        if cameraDenied || cameraUnavailable {
            notice = cameraUnavailable
                ? "Aucune caméra disponible sur cet appareil."
                : "Caméra non autorisée. Réglages > NovaMeet pour l'activer."
            return
        }
        if cameraOn {
            cameraOn = false
            capturer?.stop()
            localVideoTrack?.isEnabled = false
            for peer in peers.values { peer.setCameraEnabled(false) }
        } else {
            if startCapturer(front: frontCamera) {
                cameraOn = true
                localVideoTrack?.isEnabled = true
                for peer in peers.values { peer.setCameraEnabled(true) }
            } else {
                cameraUnavailable = true
                notice = "Caméra indisponible sur cet appareil."
            }
        }
        Haptics.soft()
    }

    func switchCamera() {
        guard canSwitchCamera else { return }
        if startCapturer(front: !frontCamera) {
            Haptics.soft()
        }
    }

    func clearNotice() { notice = nil }

    // MARK: Commentaires / réactions

    func sendComment(_ body: String) async {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let live else { return }
        do {
            try await API.postLiveComment(live.id, body: String(text.prefix(500)))
        } catch {
            notice = friendlyLiveMessage(error)
        }
    }

    func sendReaction(_ emoji: String) async {
        guard let live else { return }
        do {
            try await API.postLiveReaction(live.id, emoji: emoji)
            floatingReactions.append((id: UUID(), emoji: emoji))
            let rid = floatingReactions.last?.id
            if let rid {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    self?.floatingReactions.removeAll { $0.id == rid }
                }
            }
        } catch {
            notice = friendlyLiveMessage(error)
        }
    }

    // MARK: Modération (hôte)

    func moderate(_ user: UUID, action: String) async {
        guard isHost, let live else { return }
        do {
            try await API.moderateLive(live.id, user: user, action: action)
            await refreshParticipants()
        } catch {
            notice = friendlyLiveMessage(error)
        }
    }

    // MARK: Sortie / fin

    /// Termine le LIVE (hôte) puis nettoie tout.
    func endLive() async {
        guard let live else { return }
        try? await API.endLive(live.id)
        await finish(reason: "LIVE terminé.")
    }

    /// Quitte le LIVE (un hôte qui quitte termine le LIVE côté serveur) et nettoie tout.
    func stop() async {
        guard !stopped else { return }
        if let live, case .live = phase {
            try? await API.leaveLive(live.id)
        }
        await cleanup()
    }

    private func finish(reason: String) async {
        guard !stopped else { return }
        phase = .ended(reason)
        await cleanup()
    }

    private func cleanup() async {
        stopped = true
        pollTask?.cancel()
        pollTask = nil
        offered = []
        disconnectedSince = [:]
        for t in tasks { t.cancel() }
        tasks = []
        for peer in peers.values { peer.close() }
        peers = [:]
        remoteVideoTracks = [:]
        capturer?.stop()
        capturer = nil
        videoSource = nil
        localVideoTrack = nil
        for ch in channels { await ch.unsubscribe() }
        channels = []
        deactivateAudio()
        startedLiveId = nil
    }

    // MARK: Audio (même session que les appels vidéo, sans CallKit)

    private func activateAudio() {
        let session = RTCAudioSession.sharedInstance()
        session.useManualAudio = true
        session.lockForConfiguration()
        let cfg = RTCAudioSessionConfiguration.webRTC()
        cfg.category = AVAudioSession.Category.playAndRecord.rawValue
        cfg.mode = AVAudioSession.Mode.videoChat.rawValue
        cfg.categoryOptions = [.allowBluetooth, .defaultToSpeaker]
        do { try session.setConfiguration(cfg, active: true) }
        catch { print("[NovaMeet Live] audio config failed: \(error)") }
        session.unlockForConfiguration()
        session.isAudioEnabled = true
    }

    private func deactivateAudio() {
        let session = RTCAudioSession.sharedInstance()
        session.isAudioEnabled = false
        session.lockForConfiguration()
        try? session.setActive(false)
        session.unlockForConfiguration()
    }
}
