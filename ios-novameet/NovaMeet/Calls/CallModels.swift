import Foundation
import Supabase

/// One row of `public.calls`. Media never goes through the server; this is metadata only.
nonisolated struct CallRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let conversationId: UUID
    let callerId: UUID
    let calleeId: UUID
    let kind: String
    let status: String
    let createdAt: Date
    let answeredAt: Date?
    let endedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, kind, status
        case conversationId = "conversation_id"
        case callerId = "caller_id"
        case calleeId = "callee_id"
        case createdAt = "created_at"
        case answeredAt = "answered_at"
        case endedAt = "ended_at"
    }

    var isVideo: Bool { kind == "video" }
    var isActive: Bool { status == "ringing" || status == "accepted" }
    var duration: TimeInterval? {
        guard let answeredAt, let endedAt else { return nil }
        return endedAt.timeIntervalSince(answeredAt)
    }
}

nonisolated struct CallSignalRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let callId: UUID
    let senderId: UUID
    let kind: String
    let payload: SignalPayload
    enum CodingKeys: String, CodingKey {
        case id, kind, payload
        case callId = "call_id"
        case senderId = "sender_id"
    }
}

/// SDP for offer/answer, candidate fields for trickled ICE candidates.
nonisolated struct SignalPayload: Codable, Hashable, Sendable {
    var sdp: String?
    var candidate: String?
    var sdpMid: String?
    var sdpMLineIndex: Int32?
}

nonisolated struct CallSignalInsert: Encodable, Sendable {
    let callId: UUID
    let kind: String
    let payload: SignalPayload
    enum CodingKeys: String, CodingKey {
        case kind, payload
        case callId = "call_id"
    }
}

nonisolated struct StartCallParams: Encodable, Sendable {
    let callee: UUID
    let callKind: String
    enum CodingKeys: String, CodingKey {
        case callee
        case callKind = "call_kind"
    }
}

nonisolated struct UpdateCallParams: Encodable, Sendable {
    let targetCall: UUID
    let action: String
    enum CodingKeys: String, CodingKey {
        case action
        case targetCall = "target_call"
    }
}

nonisolated struct PushTokenParams: Encodable, Sendable {
    let pushToken: String
    let tokenKind: String
    let env: String
    enum CodingKeys: String, CodingKey {
        case env
        case pushToken = "push_token"
        case tokenKind = "token_kind"
    }
}

nonisolated struct IceServersResponse: Decodable, Sendable {
    struct Server: Decodable, Sendable {
        let urls: [String]
        let username: String?
        let credential: String?

        enum CodingKeys: String, CodingKey { case urls, username, credential }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let list = try? c.decode([String].self, forKey: .urls) { urls = list }
            else { urls = [try c.decode(String.self, forKey: .urls)] }
            username = try c.decodeIfPresent(String.self, forKey: .username)
            credential = try c.decodeIfPresent(String.self, forKey: .credential)
        }
    }
    let iceServers: [Server]
}

extension API {
    static func startCall(to callee: UUID, video: Bool) async throws -> CallRow {
        try await db.rpc("start_call", params: StartCallParams(callee: callee, callKind: video ? "video" : "audio"))
            .execute().value
    }

    @discardableResult
    static func updateCall(_ id: UUID, _ action: String) async throws -> CallRow {
        try await db.rpc("update_call", params: UpdateCallParams(targetCall: id, action: action)).execute().value
    }

    static func call(_ id: UUID) async throws -> CallRow? {
        let rows: [CallRow] = try await db.from("calls").select().eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    static func incomingRingingCalls() async throws -> [CallRow] {
        let me = try me()
        let since = iso(Date().addingTimeInterval(-45))
        return try await db.from("calls").select()
            .eq("callee_id", value: me.uuidString).eq("status", value: "ringing")
            .gt("created_at", value: since)
            .order("created_at", ascending: false).limit(1).execute().value
    }

    static func calls(in conversation: UUID) async throws -> [CallRow] {
        try await db.from("calls").select().eq("conversation_id", value: conversation.uuidString)
            .order("created_at", ascending: false).limit(100).execute().value
    }

    static func signals(_ call: UUID) async throws -> [CallSignalRow] {
        try await db.from("call_signals").select().eq("call_id", value: call.uuidString)
            .order("created_at", ascending: true).execute().value
    }

    static func sendSignal(_ call: UUID, kind: String, payload: SignalPayload) async throws {
        try await db.from("call_signals").insert(CallSignalInsert(callId: call, kind: kind, payload: payload)).execute()
    }

    static func registerPushToken(_ token: String, kind: String) async throws {
        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        try await db.rpc("register_push_token", params: PushTokenParams(pushToken: token, tokenKind: kind, env: env)).execute()
    }

    /// Fresh STUN + short-lived TURN credentials from the Rork toolkit, fetched for every call.
    static func iceServers() async throws -> [IceServersResponse.Server] {
        let configured = Config.EXPO_PUBLIC_TOOLKIT_URL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let base = configured.isEmpty ? "https://toolkit.rork.com" : configured
        guard !Config.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY.isEmpty,
              let url = URL(string: base + "/v2/webrtc/ice-servers") else {
            throw NovaError("Les appels ne sont pas configurés sur cette version de l'app.")
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Bearer \(Config.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw NovaError("Impossible de préparer l'appel (serveur de relais indisponible). Réessayez.")
        }
        return try JSONDecoder().decode(IceServersResponse.self, from: data).iceServers
    }

    /// Asks the `push` edge function to alert the other person (inert until APNs keys are configured).
    static func notifyPush(conversation: UUID? = nil, call: UUID? = nil) {
        Task.detached {
            struct Body: Encodable { let conversation_id: String?; let call_id: String? }
            let body = Body(conversation_id: conversation?.uuidString.lowercased(), call_id: call?.uuidString.lowercased())
            _ = try? await Supa.client.functions.invoke("push", options: FunctionInvokeOptions(method: .post, body: body))
        }
    }
}

/// French wording for the call errors raised by start_call / update_call.
func friendlyCallMessage(_ error: Error) -> String {
    let lower = String(describing: error).lowercased()
    if lower.contains("must follow you") { return "Vous pourrez appeler cette personne quand elle vous suivra ou vous aura écrit." }
    if lower.contains("unanswered calls") { return "Cette personne n'a pas répondu à vos derniers appels. Réessayez plus tard ou écrivez-lui." }
    if lower.contains("too many calls") { return "Trop d'appels en peu de temps. Patientez quelques minutes." }
    if lower.contains("already in a call") { return "Un appel est déjà en cours." }
    if lower.contains("call unavailable") || lower.contains("conversation unavailable") { return "Impossible d'appeler cette personne." }
    return friendlyMessage(error)
}
