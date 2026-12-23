import Foundation

/// Matériel d'activation TOTP (application d'authentification), et règle qui interdit
/// de demander un code à six chiffres avant d'avoir fourni le moyen de le générer.
///
/// Le serveur (GoTrue) génère la clé secrète unique du compte et la renvoie une seule fois,
/// avec l'URI `otpauth://`. Si l'URI manque, elle est reconstruite ici à partir de la clé :
/// le QR code et la clé de configuration sont donc toujours disponibles, et la zone de
/// saisie du code n'est jamais affichée seule.
nonisolated enum TOTPEnrollment {
    static let issuer = "NovaMeet"
    static let codeLength = 6
    static let digits = 6
    static let period = 30
    static let algorithm = "SHA1"
    /// Une clé base32 TOTP porte au moins 128 bits, soit 26 caractères ; on tolère 16
    /// pour rester compatible avec les clés de test et les serveurs qui en génèrent moins.
    static let minimumSecretLength = 16

    struct Material: Equatable {
        /// Clé base32 normalisée (majuscules, sans espaces).
        let secret: String
        /// URI `otpauth://totp/...` à encoder en QR code.
        let uri: String
        /// Compte affiché dans l'application d'authentification (« adresse e-mail »).
        let accountLabel: String
    }

    /// Majuscules, sans espace ni tiret : c'est la forme qu'attend Google Authenticator.
    static func normalize(secret: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        return String(secret.uppercased().filter { allowed.contains($0) })
    }

    static func isValidSecret(_ secret: String) -> Bool {
        let s = normalize(secret: secret)
        guard s.count >= minimumSecretLength else { return false }
        return s.allSatisfy { "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".contains($0) }
    }

    /// Construit le matériel à partir de la réponse du serveur. `uri` est utilisée telle
    /// quelle quand elle existe ; sinon elle est reconstruite depuis la clé secrète.
    /// Renvoie nil seulement si le serveur n'a fourni ni URI ni clé exploitable.
    static func material(secret: String?, uri: String?, account: String?) -> Material? {
        let normalized = normalize(secret: secret ?? "")
        let trimmedAccount = (account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmedAccount.isEmpty ? issuer : trimmedAccount
        if let uri, !uri.isEmpty {
            return Material(secret: normalized, uri: uri, accountLabel: label)
        }
        guard isValidSecret(normalized) else { return nil }
        return Material(secret: normalized, uri: uriFor(secret: normalized, account: label), accountLabel: label)
    }

    /// URI normalisée par la RFC 5545 / Key Uri Format, identique à celle des serveurs OTP.
    static func uriFor(secret: String, account: String) -> String {
        let s = normalize(secret: secret)
        let label = "\(issuer):\(account)"
        let encodedLabel = label.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? label
        return "otpauth://totp/\(encodedLabel)?secret=\(s)&issuer=\(issuer)&algorithm=\(algorithm)&digits=\(digits)&period=\(period)"
    }

    /// Clé présentée par groupes de 4 pour la saisie manuelle. La valeur copiée reste brute.
    static func grouped(_ secret: String) -> String {
        let s = normalize(secret: secret)
        var groups: [String] = []
        var index = s.startIndex
        while index < s.endIndex {
            let end = s.index(index, offsetBy: 4, limitedBy: s.endIndex) ?? s.endIndex
            groups.append(String(s[index..<end]))
            index = end
        }
        return groups.joined(separator: " ")
    }

    /// Ne garde que les chiffres, dans la limite de six : un code est toujours numérique.
    static func sanitizeCode(_ raw: String) -> String {
        String(raw.filter(\.isNumber).prefix(codeLength))
    }

    static func isValidCode(_ raw: String) -> Bool {
        sanitizeCode(raw).count == codeLength
    }

    /// Garde-fou de l'écran d'activation : on ne demande un code que si le QR code ou la
    /// clé de configuration a réellement été affiché. C'est la règle qui manquait.
    static func canAskForCode(material: Material?, materialVisible: Bool) -> Bool {
        guard let material, materialVisible else { return false }
        return !material.uri.isEmpty && isValidSecret(material.secret)
    }

    /// Conseils affichés avant la saisie du code, dans l'ordre exact du parcours.
    static var instructions: String {
        """
        1. Ouvrez votre application d'authentification (Mots de passe d'Apple, Google \
        Authenticator, Microsoft Authenticator…).
        2. Touchez « + » puis « Saisir une clé de configuration » si le QR code n'a pas pu \
        être scanné.
        3. Nommez le compte « NovaMeet » et collez la clé ci-dessus.
        4. Revenez ici : l'application affiche un code à 6 chiffres qui change toutes les \
        30 secondes. Saisissez-le pour terminer l'activation.
        """
    }
}
