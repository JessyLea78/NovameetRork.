import SwiftUI
import NaturalLanguage

/// "Meet Beyond Borders": country, language and local-time helpers shared by every screen.
nonisolated enum Borders {
    static let fr = Locale(identifier: "fr_FR")

    static func flag(_ code: String?) -> String {
        guard let code, code.count == 2 else { return "🌐" }
        let base: UInt32 = 127397
        var s = ""
        for u in code.uppercased().unicodeScalars {
            guard let scalar = UnicodeScalar(base + u.value) else { return "🌐" }
            s.unicodeScalars.append(scalar)
        }
        return s
    }

    static func countryName(_ code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        return fr.localizedString(forRegionCode: code) ?? code
    }

    static func languageName(_ code: String) -> String {
        (fr.localizedString(forLanguageCode: code) ?? code).capitalized(with: fr)
    }

    static var deviceLanguage: String { Locale.current.language.languageCode?.identifier ?? "fr" }

    /// Language detected in a short text, when the recognizer is confident enough.
    static func detectLanguage(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return nil }
        let r = NLLanguageRecognizer()
        r.processString(trimmed)
        // Mixed messages (e.g. Japanese + English) rarely reach high confidence: accept a clear leader.
        guard let lang = r.dominantLanguage,
              let p = r.languageHypotheses(withMaximum: 1)[lang], p > 0.4 else { return nil }
        return lang.rawValue.split(separator: "-").first.map(String.init)
    }

    /// The most likely language of the text that is NOT the phone's, when clearly present.
    /// Handles mixed messages where the phone's language may lead overall.
    static func foreignLanguage(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return nil }
        let device = deviceLanguage
        if let lang = foreign(in: trimmed, device: device) { return lang }
        // Second pass on non-Latin letters only (Japanese, Arabic, Cyrillic… mixed with English).
        let nonLatin = String(String.UnicodeScalarView(trimmed.unicodeScalars.filter {
            $0.value > 0x024F && $0.properties.isAlphabetic
        }))
        guard nonLatin.count >= 4 else { return nil }
        return foreign(in: nonLatin, device: device)
    }

    private static func foreign(in text: String, device: String) -> String? {
        let r = NLLanguageRecognizer()
        r.processString(text)
        let hypotheses = r.languageHypotheses(withMaximum: 3)
        // Boucle explicite : la version chaînée (map/filter/max sur un tuple nommé)
        // dépassait le budget du vérificateur de types.
        var best: (code: String, confidence: Double)?
        for (language, confidence) in hypotheses {
            let raw = language.rawValue
            let code = raw.split(separator: "-").first.map(String.init) ?? raw
            guard code != device, confidence > 0.3 else { continue }
            if best == nil || confidence > best!.confidence { best = (code, confidence) }
        }
        return best?.code
    }

    /// True when the text looks written (at least partly) in another language than the phone's.
    static func needsTranslation(_ text: String) -> Bool { foreignLanguage(text) != nil }
}

/// What someone else's clock says right now, computed from their profile time zone.
struct LocalClock {
    let zone: TimeZone
    let now: Date

    init?(_ identifier: String?, now: Date = .now) {
        guard let identifier, let z = TimeZone(identifier: identifier) else { return nil }
        zone = z
        self.now = now
    }

    var hour: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal.component(.hour, from: now)
    }

    var time: String {
        let f = DateFormatter()
        f.locale = Borders.fr
        f.timeZone = zone
        f.dateFormat = "HH:mm"
        return f.string(from: now)
    }

    /// Hours ahead (+) or behind (-) the phone, nil when identical.
    var offsetText: String? {
        let diff = zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)
        guard diff != 0 else { return nil }
        let h = Double(diff) / 3600
        let value = h == h.rounded() ? String(Int(abs(h))) : String(format: "%.1f", abs(h)).replacingOccurrences(of: ".", with: ",")
        return "\(h > 0 ? "+" : "−")\(value) h"
    }

    enum Period { case night, morning, day, evening }
    var period: Period {
        switch hour {
        case 0..<6: .night
        case 6..<11: .morning
        case 11..<19: .day
        case 19..<23: .evening
        default: .night
        }
    }

    var symbol: String {
        switch period {
        case .night: "moon.stars.fill"
        case .morning: "sunrise.fill"
        case .day: "sun.max.fill"
        case .evening: "sunset.fill"
        }
    }

    var tint: Color {
        switch period {
        case .night: Nova.violet
        case .morning: Nova.cyan
        case .day: Color(red: 1, green: 0.8, blue: 0.35)
        case .evening: Color(red: 1, green: 0.55, blue: 0.45)
        }
    }

    var isLikelyAsleep: Bool { hour < 7 || hour >= 23 }
    var isAwake: Bool { !isLikelyAsleep }
}

extension Profile {
    var flag: String { Borders.flag(country) }
    /// Local time is only shared when the member shows their location.
    func clock(now: Date = .now) -> LocalClock? { showLocation ? LocalClock(timezone, now: now) : nil }
    var placeName: String? {
        guard showLocation else { return nil }
        if let city, !city.isEmpty { return city }
        return Borders.countryName(country)
    }
    var spoken: [String] { spokenLanguages ?? (language.map { [$0] } ?? []) }
    var learning: [String] { learningLanguages ?? [] }
}

/// "🌙 23:40 à Montréal · +6 h", refreshed every minute.
struct LocalTimeChip: View {
    let profile: Profile
    var compact = false

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            if let clock = profile.clock(now: ctx.date) {
                HStack(spacing: 5) {
                    Image(systemName: clock.symbol).foregroundStyle(clock.tint)
                        .symbolRenderingMode(.hierarchical)
                    Text(label(clock)).foregroundStyle(.white)
                    if !compact, let off = clock.offsetText {
                        Text(off).foregroundStyle(Nova.secondary)
                    }
                }
                .font(compact ? .caption2.weight(.semibold) : .footnote.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, compact ? 0 : 12)
                .padding(.vertical, compact ? 0 : 7)
                .background { if !compact { Capsule().fill(clock.tint.opacity(0.12)).overlay(Capsule().strokeBorder(clock.tint.opacity(0.35), lineWidth: 1)) } }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Heure locale : \(clock.time)" + (profile.placeName.map { " à \($0)" } ?? ""))
            }
        }
    }

    private func label(_ clock: LocalClock) -> String {
        if let place = profile.placeName { return "\(clock.time) à \(place)" }
        return clock.time
    }
}

/// Small flag + country label used on cards.
struct OriginLabel: View {
    let profile: Profile?
    var body: some View {
        if let p = profile, p.showLocation, let name = p.placeName {
            HStack(spacing: 3) {
                Text(p.flag)
                Text(name).lineLimit(1)
            }
        }
    }
}
