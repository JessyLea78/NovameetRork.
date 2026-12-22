import Foundation

/// Official NovaMeet website and contact addresses (single source of truth).
enum NovaLinks {
    static let website = URL(string: "https://jessylea78.github.io/novameet-site/")!
    static let support = URL(string: "https://jessylea78.github.io/novameet-site/assistance.html")!
    static let privacyPolicy = URL(string: "https://jessylea78.github.io/novameet-site/confidentialite.html")!
    static let accountDeletion = URL(string: "https://jessylea78.github.io/novameet-site/suppression-compte.html")!

    static let contactEmail = "novameet.contact@gmail.com"
    static let supportEmail = "novameet.support@gmail.com"
    static let privacyEmail = "novameet.privacy@gmail.com"

    /// Public link of a post (Universal Link once the domain's association file is published).
    /// Opening it never bypasses the post's visibility: the app and the web page re-check access.
    static func post(_ id: UUID) -> URL {
        URL(string: "https://\(Supa.webHost)/p/\(id.uuidString.lowercased())")!
    }

    /// Public invitation link (the code is re-checked by the server when used).
    static func invite(_ code: String) -> URL {
        URL(string: "https://\(Supa.webHost)/i/\(code)")!
    }

    /// Extracts a post id from `https://<site>/p/<uuid>`, the older `…/p/?id=<uuid>`, or `novameet://p/<uuid>`.
    static func postId(from url: URL) -> UUID? {
        let host = url.host?.lowercased() ?? ""
        if url.scheme == "novameet" {
            guard host == "p" else { return nil }
            return UUID(uuidString: url.lastPathComponent)
        }
        if host == Supa.webHost {
            let parts = url.pathComponents.filter { $0 != "/" }
            guard parts.count == 2, parts[0] == "p" else { return nil }
            return UUID(uuidString: parts[1])
        }
        guard host == "jessylea78.github.io", url.path.contains("/p"),
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = c.queryItems?.first(where: { $0.name == "id" })?.value else { return nil }
        return UUID(uuidString: raw)
    }

    /// Universal Link personnel d'un compte fondateur. La route `/r/` est distincte
    /// des invitations fondateur `/i/` et s'ouvre dans l'app quand elle est installée.
    /// Après App Store, le destinataire doit rouvrir le même lien; aucun code à saisir.
    static func referral(_ username: String) -> URL {
        let clean = username.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(string: "https://\(Supa.webHost)/r/\(clean)") ?? URL(string: "https://\(Supa.webHost)/r")!
    }

    /// Extrait le pseudo du fondateur depuis `novameet://r/<u>` ou `https://<site>/r/<u>`.
    /// Les invitations `/i/` ne sont jamais traitées comme des parrainages.
    static func referralCode(from url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        let raw: String?
        if url.scheme == "novameet", host == "r" { raw = parts.first }
        else if host == Supa.webHost, parts.count == 2, parts[0] == "r" { raw = parts[1] }
        else if host == "jessylea78.github.io", parts.count == 3, parts[0] == "novameet-site", parts[1] == "r" {
            raw = parts[2]
        } else { raw = nil }
        guard let raw,
              raw.range(of: "^[A-Za-z0-9_.]{3,30}$", options: .regularExpression) != nil else { return nil }
        return raw.lowercased()
    }

    /// Extracts either the canonical founder-invite query, the legacy custom scheme,
    /// or a universal /i/<code> link. The token's case is preserved (hashes are case-sensitive).
    static func inviteCode(from url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryValue = components?.queryItems?.first(where: { $0.name == "code" || $0.name == "token" })?.value
        let raw: String?
        if url.scheme == "novameet", host == "founder-invite" { raw = queryValue }
        else if url.scheme == "novameet", host == "invite" { raw = parts.first ?? queryValue }
        else if host == Supa.webHost, parts.count == 2, parts[0] == "i" { raw = parts[1] }
        else if host == "jessylea78.github.io", parts.count == 3, parts[0] == "novameet-site", parts[1] == "i" { raw = parts[2] }
        else { raw = nil }
        guard let raw, raw.count >= 4, raw.count <= 64,
              raw.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else { return nil }
        return raw
    }

    static func founderInviteScheme(_ code: String) -> URL? {
        var components = URLComponents()
        components.scheme = "novameet"
        components.host = "founder-invite"
        components.queryItems = [URLQueryItem(name: isShortCode(code) ? "code" : "token", value: code)]
        return components.url
    }

    /// Codes are generated from ABCDEFGHJKLMNPQRSTUVWXYZ23456789 (8 chars).
    static func isShortCode(_ value: String) -> Bool {
        value.count == 8 && value.uppercased().allSatisfy { "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".contains($0) }
    }

    static func isLongInviteToken(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy(\.isHexDigit)
    }

    static func mail(_ address: String, subject: String) -> URL {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject)]
        return c.url ?? URL(string: "mailto:\(address)")!
    }
}
