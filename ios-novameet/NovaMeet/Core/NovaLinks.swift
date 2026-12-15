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

    /// Extracts an invitation code from `https://<site>/i/<code>` or `novameet://invite/<code>`.
    static func inviteCode(from url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        let raw: String?
        if url.scheme == "novameet", host == "invite" { raw = parts.first }
        else if host == Supa.webHost, parts.count == 2, parts[0] == "i" { raw = parts[1] }
        else { raw = nil }
        guard let raw, raw.count >= 4, raw.count <= 64, raw.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else { return nil }
        return raw
    }

    static func mail(_ address: String, subject: String) -> URL {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject)]
        return c.url ?? URL(string: "mailto:\(address)")!
    }
}
