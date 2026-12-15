import Foundation
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision
import AVFoundation

// MARK: - Looks

/// Colour filters shared by the camera, the editor and the exports (Core Image only, on-device).
nonisolated enum NovaFilter: String, CaseIterable, Identifiable, Sendable {
    case none, glow, vivid, neon, dream, retro, noir, chrome, comic, frost, cinema, warm, portrait

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Original"
        case .glow: "Éclat"
        case .vivid: "Vif"
        case .neon: "Néon"
        case .dream: "Rêve"
        case .retro: "Vintage"
        case .noir: "Noir"
        case .chrome: "Chrome"
        case .comic: "BD"
        case .frost: "Froid"
        case .cinema: "Cinéma"
        case .warm: "Chaud"
        case .portrait: "Portrait"
        }
    }
    /// Colours of the round swatch shown in the filter strip.
    var swatch: [UIColor] {
        switch self {
        case .none: [.darkGray, .gray]
        case .glow: [UIColor(red: 1, green: 0.85, blue: 0.5, alpha: 1), .white]
        case .vivid: [UIColor(red: 1, green: 0.2, blue: 0.4, alpha: 1), UIColor(red: 0.2, green: 0.95, blue: 0.6, alpha: 1)]
        case .neon: [UIColor(red: 0.69, green: 0.15, blue: 1, alpha: 1), UIColor(red: 0, green: 0.75, blue: 1, alpha: 1)]
        case .dream: [UIColor(red: 1, green: 0.18, blue: 0.65, alpha: 1), UIColor(red: 0.8, green: 0.7, blue: 1, alpha: 1)]
        case .retro: [UIColor(red: 0.85, green: 0.6, blue: 0.3, alpha: 1), UIColor(red: 0.4, green: 0.3, blue: 0.2, alpha: 1)]
        case .noir: [.black, .lightGray]
        case .chrome: [UIColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1), UIColor(red: 0.95, green: 0.8, blue: 0.3, alpha: 1)]
        case .comic: [.white, .black]
        case .frost: [UIColor(red: 0.6, green: 0.85, blue: 1, alpha: 1), .white]
        case .cinema: [UIColor(red: 0.1, green: 0.45, blue: 0.5, alpha: 1), UIColor(red: 0.95, green: 0.55, blue: 0.2, alpha: 1)]
        case .warm: [UIColor(red: 1, green: 0.7, blue: 0.35, alpha: 1), UIColor(red: 0.95, green: 0.4, blue: 0.2, alpha: 1)]
        case .portrait: [UIColor(red: 0.65, green: 0.7, blue: 0.8, alpha: 1), UIColor(red: 0.3, green: 0.35, blue: 0.5, alpha: 1)]
        }
    }
}

/// Fun effects drawn on the face. They follow Vision face landmarks in 2D (no ARKit, no depth).
nonisolated enum FaceEffect: String, CaseIterable, Identifiable, Sendable {
    case none, shades, crown, hearts, clown, blush, stars
    case topHat, flowers, heartEyes, starEyes, fire, spotlight, neonHalo
    case makeup, dog, cat, masquerade, superhero, warp, bubbles
    case glitter, bokeh

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Aucun"
        case .shades: "Lunettes"
        case .crown: "Couronne"
        case .hearts: "Cœurs"
        case .clown: "Nez rouge"
        case .blush: "Joues roses"
        case .stars: "Étoiles"
        case .topHat: "Haut-de-forme"
        case .flowers: "Couronne fleurie"
        case .heartEyes: "Yeux cœur"
        case .starEyes: "Yeux étoiles"
        case .fire: "En feu"
        case .spotlight: "Projecteur"
        case .neonHalo: "Halo néon"
        case .makeup: "Maquillage"
        case .dog: "Chien"
        case .cat: "Chat"
        case .masquerade: "Mascarade"
        case .superhero: "Super-héros"
        case .warp: "Distorsion"
        case .bubbles: "Bulles"
        case .glitter: "Paillettes dorées"
        case .bokeh: "Lumières bokeh"
        }
    }
    var glyph: String {
        switch self {
        case .none: "⊘"
        case .shades: "🕶️"
        case .crown: "👑"
        case .hearts: "💖"
        case .clown: "🔴"
        case .blush: "😊"
        case .stars: "✨"
        case .topHat: "🎩"
        case .flowers: "🌸"
        case .heartEyes: "❤️"
        case .starEyes: "⭐️"
        case .fire: "🔥"
        case .spotlight: "🔦"
        case .neonHalo: "💫"
        case .makeup: "💄"
        case .dog: "🐶"
        case .cat: "🐱"
        case .masquerade: "🎭"
        case .superhero: "🦸"
        case .warp: "🌀"
        case .bubbles: "🫧"
        case .glitter: "✨"
        case .bokeh: "💫"
        }
    }

    /// Effects drawn over the whole frame (no face needed).
    var isOverlay: Bool {
        switch self {
        case .bokeh, .bubbles: true
        default: false
        }
    }
}

/// One entry of the look picker: a colour filter or a face effect. Used for categories and favourites.
nonisolated enum LookItem: Hashable, Identifiable, Sendable {
    case filter(NovaFilter)
    case effect(FaceEffect)

    var id: String {
        switch self {
        case .filter(let f): "f." + f.rawValue
        case .effect(let e): "e." + e.rawValue
        }
    }
    init?(id: String) {
        let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[0] == "f", let f = NovaFilter(rawValue: parts[1]), f != .none { self = .filter(f); return }
        if parts[0] == "e", let e = FaceEffect(rawValue: parts[1]), e != .none { self = .effect(e); return }
        return nil
    }
    var title: String {
        switch self {
        case .filter(let f): f.title
        case .effect(let e): e.title
        }
    }
}

/// Picker categories. Every listed item is fully implemented in `NovaImaging`.
nonisolated enum LookCategory: String, CaseIterable, Identifiable, Sendable {
    case beauty, fun, artistic, effects, favorites
    var id: String { rawValue }
    var title: String {
        switch self {
        case .beauty: "Beauté"
        case .fun: "Amusant"
        case .artistic: "Artistique"
        case .effects: "Effets"
        case .favorites: "Favoris"
        }
    }
    var items: [LookItem] {
        switch self {
        case .beauty: return [.filter(.glow), .filter(.dream), .effect(.blush), .effect(.makeup)]
        case .fun: return [.effect(.shades), .effect(.crown), .effect(.topHat), .effect(.flowers), .effect(.hearts),
                           .effect(.heartEyes), .effect(.starEyes), .effect(.clown), .effect(.dog), .effect(.cat),
                    .effect(.masquerade), .effect(.superhero), .effect(.fire), .effect(.stars), .effect(.bubbles), .effect(.warp)]
        case .artistic: return [.filter(.retro), .filter(.noir), .filter(.chrome), .filter(.comic), .filter(.frost), .filter(.warm)]
        case .effects: return [.filter(.neon), .filter(.vivid), .filter(.cinema), .filter(.portrait), .effect(.spotlight), .effect(.neonHalo)]
        case .favorites: return []
        }
    }
}

/// Favourite looks, kept on this device only.
enum LookFavorites {
    private static let key = "nova.look.favorites"
    static func load() -> [LookItem] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(LookItem.init(id:))
    }
    static func save(_ items: [LookItem]) {
        UserDefaults.standard.set(items.map(\.id), forKey: key)
    }
}

nonisolated struct FilterLook: Equatable, Sendable {
    var filter: NovaFilter = .none
    var intensity: Double = 0.75
    var effect: FaceEffect = .none
    /// Face-aware skin smoothing and glow, 0 (off) … 1. Combines with any filter or effect.
    var beauty: Double = 0
    var isIdentity: Bool { (filter == .none || intensity <= 0.01) && effect == .none && beauty <= 0.01 }
    /// Vision face landmarks are only computed when something actually follows the face.
    var needsFaces: Bool { (!effect.isOverlay && effect != .none) || beauty > 0.01 || filter == .portrait }
}

/// One face found by Vision, in the image's own coordinates (origin bottom-left, like Core Image).
nonisolated struct FaceGeometry: Sendable {
    let box: CGRect
    let leftEye: CGPoint
    let rightEye: CGPoint
    let nose: CGPoint?
    var mouth: CGPoint? = nil
    var mouthWidth: CGFloat = 0

    var eyeCenter: CGPoint { CGPoint(x: (leftEye.x + rightEye.x) / 2, y: (leftEye.y + rightEye.y) / 2) }
    var eyeDistance: CGFloat { max(hypot(rightEye.x - leftEye.x, rightEye.y - leftEye.y), box.width * 0.3) }
    var angle: CGFloat { atan2(rightEye.y - leftEye.y, rightEye.x - leftEye.x) }
    /// Unit vector pointing to the top of the head.
    var up: CGPoint { CGPoint(x: -sin(angle), y: cos(angle)) }
    /// Unit vector pointing to the face's right side in the image.
    var right: CGPoint { CGPoint(x: cos(angle), y: sin(angle)) }

    func scaled(_ s: CGFloat) -> FaceGeometry {
        func p(_ v: CGPoint) -> CGPoint { CGPoint(x: v.x * s, y: v.y * s) }
        return FaceGeometry(box: CGRect(x: box.minX * s, y: box.minY * s, width: box.width * s, height: box.height * s),
                            leftEye: p(leftEye), rightEye: p(rightEye), nose: nose.map(p),
                            mouth: mouth.map(p), mouthWidth: mouthWidth * s)
    }
}

/// Emoji sprites rendered once and reused for every frame.
nonisolated final class SpriteCache: @unchecked Sendable {
    static let shared = SpriteCache()
    private let lock = NSLock()
    private var sprites: [String: CIImage] = [:]

    func sprite(_ emoji: String) -> CIImage {
        lock.lock(); defer { lock.unlock() }
        if let s = sprites[emoji] { return s }
        let side: CGFloat = 256
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let text = emoji as NSString
            let font = UIFont.systemFont(ofSize: side * 0.82)
            let attrs: [NSAttributedString.Key: Any] = [.font: font]
            let size = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attrs)
        }
        let ci = img.cgImage.map { CIImage(cgImage: $0) } ?? CIImage.empty()
        sprites[emoji] = ci
        return ci
    }
}

/// Small deterministic RNG for stable decorative speckles.
nonisolated struct SeededRNG: Sendable {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 33) & 0xFFFFF) / Double(0xFFFFF)
    }
}

/// Accessories drawn once in Core Graphics (dog/cat ears and muzzles, masks,
/// overlay tiles) and reused as CIImage sprites on every frame.
nonisolated final class NovaDrawnSprites: @unchecked Sendable {
    static let shared = NovaDrawnSprites()
    private let lock = NSLock()
    private var cache: [String: CIImage] = [:]

    func sprite(_ key: String) -> CIImage {
        lock.lock(); defer { lock.unlock() }
        if let s = cache[key] { return s }
        let img = draw(key)
        let ci = img.cgImage.map { CIImage(cgImage: $0) } ?? CIImage.empty()
        cache[key] = ci
        return ci
    }

    private func canvas(_ w: CGFloat, _ h: CGFloat) -> (UIGraphicsImageRenderer, CGRect) {
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        return (UIGraphicsImageRenderer(size: rect.size, format: format), rect)
    }

    private func draw(_ key: String) -> UIImage {
        switch key {
        case "dogEars":
            let (r, rect) = canvas(512, 256)
            return r.image { ctx in
                let c = ctx.cgContext
                let brown = UIColor(red: 0.42, green: 0.27, blue: 0.15, alpha: 1)
                let dark = UIColor(red: 0.3, green: 0.18, blue: 0.09, alpha: 1)
                for side in [-1, 1] {
                    let cx: CGFloat = side < 0 ? 108 : 404
                    let ear = UIBezierPath(ovalIn: CGRect(x: cx - 62, y: 18, width: 124, height: 220))
                    brown.setFill(); ear.fill()
                    dark.setFill()
                    UIBezierPath(ovalIn: CGRect(x: cx - 34, y: 52, width: 68, height: 150)).fill()
                    c.saveGState(); c.translateBy(x: CGFloat(cx), y: 20); c.rotate(by: CGFloat(side) * -0.18); c.translateBy(x: CGFloat(-cx), y: -20)
                    brown.setFill(); UIBezierPath(ovalIn: CGRect(x: cx - 62, y: 18, width: 124, height: 220)).fill()
                    c.restoreGState()
                }
                _ = rect
            }
        case "dogMuzzle":
            let (r, _) = canvas(384, 256)
            return r.image { _ in
                let tan = UIColor(red: 0.92, green: 0.8, blue: 0.62, alpha: 1)
                tan.setFill(); UIBezierPath(ovalIn: CGRect(x: 52, y: 40, width: 280, height: 176)).fill()
                UIColor(red: 0.16, green: 0.12, blue: 0.1, alpha: 1).setFill()
                UIBezierPath(ovalIn: CGRect(x: 152, y: 52, width: 80, height: 58)).fill()
                UIColor(red: 0.98, green: 0.45, blue: 0.55, alpha: 1).setFill()
                UIBezierPath(ovalIn: CGRect(x: 162, y: 158, width: 60, height: 82)).fill()
                UIColor(white: 0.25, alpha: 1).setStroke()
                let line = UIBezierPath(); line.lineWidth = 6; line.lineCapStyle = .round
                line.move(to: CGPoint(x: 192, y: 110)); line.addLine(to: CGPoint(x: 192, y: 156))
                line.move(to: CGPoint(x: 192, y: 156)); line.addCurve(to: CGPoint(x: 148, y: 190), controlPoint1: CGPoint(x: 180, y: 178), controlPoint2: CGPoint(x: 160, y: 180))
                line.move(to: CGPoint(x: 192, y: 156)); line.addCurve(to: CGPoint(x: 236, y: 190), controlPoint1: CGPoint(x: 204, y: 178), controlPoint2: CGPoint(x: 224, y: 180))
                line.stroke()
            }
        case "catEars":
            let (r, _) = canvas(512, 256)
            return r.image { _ in
                let orange = UIColor(red: 0.96, green: 0.55, blue: 0.2, alpha: 1)
                let pink = UIColor(red: 1, green: 0.62, blue: 0.72, alpha: 1)
                for side in [-1, 1] {
                    let baseX: CGFloat = side < 0 ? 70 : 442
                    let tipX: CGFloat = side < 0 ? 30 : 482
                    let tri = UIBezierPath()
                    tri.move(to: CGPoint(x: baseX, y: 250)); tri.addLine(to: CGPoint(x: tipX, y: 20)); tri.addLine(to: CGPoint(x: baseX + (side < 0 ? 150 : -150), y: 250)); tri.close()
                    orange.setFill(); tri.fill()
                    let inner = UIBezierPath()
                    inner.move(to: CGPoint(x: baseX + (side < 0 ? 22 : -22), y: 235)); inner.addLine(to: CGPoint(x: tipX + (side < 0 ? 14 : -14), y: 70)); inner.addLine(to: CGPoint(x: baseX + (side < 0 ? 105 : -105), y: 235)); inner.close()
                    pink.setFill(); inner.fill()
                }
            }
        case "catMuzzle":
            let (r, _) = canvas(384, 256)
            return r.image { _ in
                let pink = UIColor(red: 1, green: 0.45, blue: 0.6, alpha: 1)
                pink.setFill()
                let nose = UIBezierPath()
                nose.move(to: CGPoint(x: 162, y: 84)); nose.addLine(to: CGPoint(x: 222, y: 84)); nose.addLine(to: CGPoint(x: 192, y: 122)); nose.close(); nose.fill()
                UIColor(white: 0.3, alpha: 0.9).setStroke()
                let whisker = UIBezierPath(); whisker.lineWidth = 5; whisker.lineCapStyle = .round
                for dy: CGFloat in [-28, 0, 28] {
                    whisker.move(to: CGPoint(x: 178, y: 112)); whisker.addLine(to: CGPoint(x: 30, y: 112 + dy * 1.6))
                    whisker.move(to: CGPoint(x: 206, y: 112)); whisker.addLine(to: CGPoint(x: 354, y: 112 + dy * 1.6))
                }
                whisker.stroke()
            }
        case "masquerade":
            let (r, _) = canvas(640, 320)
            return r.image { _ in
                let black = UIColor(red: 0.08, green: 0.07, blue: 0.12, alpha: 0.97)
                let gold = UIColor(red: 0.92, green: 0.75, blue: 0.35, alpha: 1)
                let mask = UIBezierPath()
                mask.move(to: CGPoint(x: 40, y: 140))
                mask.addCurve(to: CGPoint(x: 320, y: 70), controlPoint1: CGPoint(x: 140, y: 90), controlPoint2: CGPoint(x: 220, y: 70))
                mask.addCurve(to: CGPoint(x: 600, y: 140), controlPoint1: CGPoint(x: 420, y: 70), controlPoint2: CGPoint(x: 500, y: 90))
                mask.addCurve(to: CGPoint(x: 320, y: 240), controlPoint1: CGPoint(x: 460, y: 230), controlPoint2: CGPoint(x: 180, y: 230))
                mask.close()
                black.setFill(); mask.fill()
                gold.setStroke(); mask.lineWidth = 7; mask.stroke()
                // Punch real eye holes (destinationOut via .clear erases to transparent).
                let cg = UIGraphicsGetCurrentContext()!
                cg.saveGState(); cg.setBlendMode(.clear)
                for cx: CGFloat in [205, 435] {
                    UIBezierPath(ovalIn: CGRect(x: cx - 62, y: 118, width: 124, height: 64)).fill()
                }
                cg.restoreGState()
                gold.setStroke(); mask.lineWidth = 7; mask.stroke()
                // Gold dots + plume.
                gold.setFill()
                for x: CGFloat in [110, 320, 530] { UIBezierPath(ovalIn: CGRect(x: x - 11, y: 205, width: 22, height: 22)).fill() }
                UIColor(red: 0.7, green: 0.15, blue: 0.55, alpha: 1).setFill()
                for i in 0..<3 {
                    let plume = UIBezierPath(ovalIn: CGRect(x: 520 + CGFloat(i) * 22, y: 8, width: 30, height: 130))
                    plume.fill()
                }
            }
        case "superhero":
            let (r, _) = canvas(640, 300)
            return r.image { _ in
                let blue = UIColor(red: 0.12, green: 0.3, blue: 0.85, alpha: 0.98)
                let redBand = UIColor(red: 0.85, green: 0.15, blue: 0.25, alpha: 0.98)
                let mask = UIBezierPath()
                mask.move(to: CGPoint(x: 36, y: 128))
                mask.addCurve(to: CGPoint(x: 320, y: 56), controlPoint1: CGPoint(x: 150, y: 66), controlPoint2: CGPoint(x: 230, y: 56))
                mask.addCurve(to: CGPoint(x: 604, y: 128), controlPoint1: CGPoint(x: 410, y: 56), controlPoint2: CGPoint(x: 490, y: 66))
                mask.addCurve(to: CGPoint(x: 320, y: 212), controlPoint1: CGPoint(x: 450, y: 206), controlPoint2: CGPoint(x: 190, y: 206))
                mask.close()
                blue.setFill(); mask.fill()
                redBand.setStroke(); mask.lineWidth = 13; mask.stroke()
                UIColor.white.setFill()
                for cx: CGFloat in [208, 432] {
                    let eye = UIBezierPath()
                    eye.move(to: CGPoint(x: cx - 66, y: 132))
                    eye.addQuadCurve(to: CGPoint(x: cx + 66, y: 132), controlPoint: CGPoint(x: cx, y: 96))
                    eye.addQuadCurve(to: CGPoint(x: cx - 66, y: 132), controlPoint: CGPoint(x: cx, y: 168))
                    eye.close(); eye.fill()
                }
            }
        case "overlayBokeh":
            let (r, _) = canvas(512, 512)
            return r.image { _ in
                var rng = SeededRNG(state: 11)
                let cols: [UIColor] = [UIColor(red: 0, green: 0.75, blue: 1, alpha: 1), UIColor(red: 1, green: 0.18, blue: 0.65, alpha: 1), UIColor(red: 1, green: 0.75, blue: 0.25, alpha: 1), UIColor(white: 1, alpha: 1)]
                for _ in 0..<26 {
                    let x = CGFloat(rng.next()) * 512, y = CGFloat(rng.next()) * 512
                    let rad = 14 + CGFloat(rng.next()) * 38
                    cols[Int(rng.next() * Double(cols.count)) % cols.count].withAlphaComponent(0.10 + CGFloat(rng.next()) * 0.18).setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)).fill()
                }
            }
        case "overlayBubbles":
            let (r, _) = canvas(512, 512)
            return r.image { _ in
                var rng = SeededRNG(state: 23)
                for _ in 0..<34 {
                    let x = 24 + CGFloat(rng.next()) * 464, y = 24 + CGFloat(rng.next()) * 464
                    let rad = 8 + CGFloat(rng.next()) * 26
                    UIColor(white: 1, alpha: 0.16).setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)).fill()
                    UIColor(white: 0.75, alpha: 0.85).setStroke()
                    let ring = UIBezierPath(ovalIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)); ring.lineWidth = 2.5; ring.stroke()
                    UIColor(white: 1, alpha: 0.9).setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - rad * 0.42, y: y - rad * 0.48, width: rad * 0.34, height: rad * 0.22)).fill()
                }
            }
        default:
            let (r, _) = canvas(64, 64)
            return r.image { _ in }
        }
    }
}

// MARK: - Processing

nonisolated enum NovaImaging {
    /// Single Metal-backed context shared by preview, photo and video rendering.
    static let context: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        }
        return CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: false])
    }()

    /// Full look: colour filter at the chosen intensity, then the face effect on top.
    static func apply(_ look: FilterLook, to image: CIImage, faces: [FaceGeometry]) -> CIImage {
        var out = image
        if look.beauty > 0.01 { out = beautify(out, faces: faces, amount: look.beauty) }
        if look.effect == .warp, !faces.isEmpty {
            out = warp(out, faces: faces, intensity: look.intensity)
        }
        if look.filter == .portrait {
            out = portraitBlur(out, intensity: look.intensity)
        } else {
            out = filtered(look.filter, intensity: look.intensity, image: out)
        }
        if look.effect != .none, !faces.isEmpty, !look.effect.isOverlay {
            out = faceOverlay(look.effect, faces: faces, over: out, intensity: look.intensity)
        }
        if look.effect.isOverlay {
            out = overlay(look.effect, intensity: look.intensity, over: out)
        }
        if look.filter == .cinema {
            out = cinemaBars(out, intensity: look.intensity)
        }
        return out.cropped(to: image.extent)
    }

    /// Whole-frame overlays (bokeh, bubbles) tiled from drawn sprites.
    static func overlay(_ effect: FaceEffect, intensity: Double, over image: CIImage) -> CIImage {
        guard intensity > 0.01 else { return image }
        let key: String
        switch effect {
        case .bokeh: key = "overlayBokeh"
        case .bubbles: key = "overlayBubbles"
        default: return image
        }
        let tile = NovaDrawnSprites.shared.sprite(key)
        let ext = image.extent
        let tileSide = max(ext.width, ext.height) * 0.85
        let s = tileSide / max(tile.extent.width, 1)
        var out = image
        var y = ext.minY - tileSide * 0.2
        while y < ext.maxY {
            var x = ext.minX - tileSide * 0.2
            while x < ext.maxX {
                let t = CGAffineTransform(translationX: -tile.extent.width / 2, y: -tile.extent.height / 2)
                    .concatenating(CGAffineTransform(scaleX: s, y: s))
                    .concatenating(CGAffineTransform(translationX: x + tileSide / 2, y: y + tileSide / 2))
                out = tile.transformed(by: t).composited(over: out)
                x += tileSide
            }
            y += tileSide
        }
        return intensity >= 0.99 ? out.cropped(to: ext) : dissolve(image, out.cropped(to: ext), intensity)
    }

    /// Bump distortion centred on the first nose (fun warp effect).
    private static func warp(_ image: CIImage, faces: [FaceGeometry], intensity: Double) -> CIImage {
        guard let f = faces.first else { return image }
        let center = f.nose ?? f.eyeCenter
        let b = CIFilter.bumpDistortion()
        b.inputImage = image
        b.center = center
        b.radius = Float(max(f.box.width, f.box.height) * 0.9)
        b.scale = Float(-2.2 * max(0.1, intensity))
        return (b.outputImage ?? image).cropped(to: image.extent)
    }

    /// 2.39:1 letterbox bars (cinema filter).
    private static func cinemaBars(_ image: CIImage, intensity: Double) -> CIImage {
        guard intensity > 0.01 else { return image }
        let ext = image.extent
        let targetH = ext.width / 2.39
        guard targetH < ext.height else { return image }
        let barH = (ext.height - targetH) / 2 * CGFloat(intensity)
        guard barH > 0 else { return image }
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1))
        let top = black.cropped(to: CGRect(x: ext.minX, y: ext.maxY - barH, width: ext.width, height: barH))
        let bottom = black.cropped(to: CGRect(x: ext.minX, y: ext.minY, width: ext.width, height: barH))
        return top.composited(over: bottom.composited(over: image)).cropped(to: ext)
    }

    // MARK: Portrait (person segmentation)

    static let portraitTracker = PortraitMaskTracker()

    /// Background blur keeping the person sharp (Vision segmentation, cached/throttled).
    static func portraitBlur(_ image: CIImage, intensity: Double) -> CIImage {
        guard intensity > 0.01, let mask = portraitTracker.mask(for: image) else { return image }
        let ext = image.extent
        let unit = max(ext.width, ext.height) / 1080
        let sigma = (2 + 16 * unit) * max(0.1, intensity)
        let blurred = image.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: ext)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = image
        blend.backgroundImage = blurred
        blend.maskImage = mask
        return (blend.outputImage ?? image).cropped(to: ext)
    }

    static func filtered(_ filter: NovaFilter, intensity: Double, image: CIImage) -> CIImage {
        guard filter != .none, intensity > 0.01 else { return image }
        let extent = image.extent
        let unit = max(extent.width, extent.height) / 1080
        let full: CIImage
        switch filter {
        case .none:
            return image
        case .glow:
            let bloom = CIFilter.bloom()
            bloom.inputImage = image
            bloom.radius = Float(10 * unit)
            bloom.intensity = 0.7
            let exp = CIFilter.exposureAdjust()
            exp.inputImage = bloom.outputImage
            exp.ev = 0.25
            full = exp.outputImage ?? image
        case .vivid:
            let vib = CIFilter.vibrance()
            vib.inputImage = image
            vib.amount = 0.9
            let c = CIFilter.colorControls()
            c.inputImage = vib.outputImage
            c.contrast = 1.12
            c.saturation = 1.18
            full = c.outputImage ?? image
        case .neon:
            let fc = CIFilter.falseColor()
            fc.inputImage = image
            fc.color0 = CIColor(red: 0.16, green: 0.02, blue: 0.36)
            fc.color1 = CIColor(red: 0.0, green: 0.86, blue: 1.0)
            let mixed = dissolve(image, fc.outputImage ?? image, 0.55)
            let bloom = CIFilter.bloom()
            bloom.inputImage = mixed
            bloom.radius = Float(8 * unit)
            bloom.intensity = 0.6
            full = bloom.outputImage ?? mixed
        case .dream:
            let mono = CIFilter.colorMonochrome()
            mono.inputImage = image
            mono.color = CIColor(red: 1, green: 0.55, blue: 0.85)
            mono.intensity = 0.28
            let bloom = CIFilter.bloom()
            bloom.inputImage = mono.outputImage
            bloom.radius = Float(14 * unit)
            bloom.intensity = 0.55
            let c = CIFilter.colorControls()
            c.inputImage = bloom.outputImage
            c.brightness = 0.04
            full = c.outputImage ?? image
        case .retro:
            let t = CIFilter.photoEffectTransfer()
            t.inputImage = image
            let v = CIFilter.vignette()
            v.inputImage = t.outputImage
            v.intensity = 0.9
            v.radius = Float(2 * unit)
            full = v.outputImage ?? image
        case .noir:
            let n = CIFilter.photoEffectNoir()
            n.inputImage = image
            full = n.outputImage ?? image
        case .chrome:
            let n = CIFilter.photoEffectChrome()
            n.inputImage = image
            full = n.outputImage ?? image
        case .comic:
            let n = CIFilter.comicEffect()
            n.inputImage = image
            full = n.outputImage ?? image
        case .frost:
            let t = CIFilter.temperatureAndTint()
            t.inputImage = image
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: 4700, y: 0)
            let c = CIFilter.colorControls()
            c.inputImage = t.outputImage
            c.saturation = 0.82
            c.brightness = 0.04
            full = c.outputImage ?? image
        case .warm:
            let t = CIFilter.temperatureAndTint()
            t.inputImage = image
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: 4200, y: 8)
            let c = CIFilter.colorControls()
            c.inputImage = t.outputImage
            c.saturation = 1.12
            c.brightness = 0.03
            full = c.outputImage ?? image
        case .cinema:
            // Teal shadows / orange highlights LUT approximation via colour matrix.
            let m = CIFilter.colorMatrix()
            m.inputImage = image
            m.rVector = CIVector(x: 1.12, y: -0.10, z: 0.02, w: 0)
            m.gVector = CIVector(x: -0.06, y: 1.02, z: 0.08, w: 0)
            m.bVector = CIVector(x: -0.02, y: 0.10, z: 0.82, w: 0)
            m.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            m.biasVector = CIVector(x: 0.03, y: 0.0, z: -0.02, w: 0)
            let c = CIFilter.colorControls()
            c.inputImage = m.outputImage
            c.contrast = 1.16
            c.saturation = 1.08
            let v = CIFilter.vignette()
            v.inputImage = c.outputImage
            v.intensity = 0.55
            v.radius = Float(2.2 * unit)
            full = v.outputImage ?? image
        case .portrait:
            // Handled in `apply` (segmentation); no colour change here.
            full = image
        }
        let result = full.cropped(to: extent)
        return intensity >= 0.99 ? result : dissolve(image, result, intensity)
    }

    /// Beauty: skin smoothing limited to the detected faces (soft elliptical masks), edge recovery,
    /// a touch of light and warmth. Without a face it falls back to a very light global softening.
    static func beautify(_ image: CIImage, faces: [FaceGeometry], amount: Double) -> CIImage {
        let extent = image.extent
        let unit = max(extent.width, extent.height) / 1080
        let a = max(0, min(1, amount))
        let smooth = image.clampedToExtent().applyingGaussianBlur(sigma: Double(2 + 5 * unit) * (0.5 + a)).cropped(to: extent)
        let soft = dissolve(image, smooth, 0.25 + 0.45 * a)
        let sharp = CIFilter.sharpenLuminance()
        sharp.inputImage = soft
        sharp.sharpness = Float(0.3 + 0.3 * a)
        sharp.radius = Float(1.6 * unit)
        let colors = CIFilter.colorControls()
        colors.inputImage = sharp.outputImage ?? soft
        colors.brightness = Float(0.045 * a)
        colors.saturation = Float(1 + 0.06 * a)
        let warm = CIFilter.temperatureAndTint()
        warm.inputImage = colors.outputImage
        warm.neutral = CIVector(x: 6500, y: 0)
        warm.targetNeutral = CIVector(x: 6500 + 450 * a, y: 6 * a)
        let treated = (warm.outputImage ?? soft).cropped(to: extent)

        guard !faces.isEmpty else {
            return dissolve(image, treated, 0.35 * a)
        }
        // Mask: one soft ellipse per face (white = beautified), black elsewhere.
        var mask = CIImage(color: .black).cropped(to: extent)
        for f in faces {
            let c = CGPoint(x: f.box.midX, y: f.box.midY)
            let r = max(f.box.width, f.box.height) * 0.62
            let g = CIFilter.radialGradient()
            g.center = c
            g.radius0 = Float(r * 0.55)
            g.radius1 = Float(r)
            g.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
            g.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let blob = g.outputImage?.cropped(to: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) else { continue }
            // Stretch vertically to follow the face's shape, around its centre.
            let sy = f.box.height / max(f.box.width, 1)
            let t = CGAffineTransform(translationX: -c.x, y: -c.y)
                .concatenating(CGAffineTransform(scaleX: 1, y: max(1, min(1.5, sy * 1.1))))
                .concatenating(CGAffineTransform(rotationAngle: f.angle))
                .concatenating(CGAffineTransform(translationX: c.x, y: c.y))
            mask = blob.transformed(by: t).composited(over: mask)
        }
        let blend = CIFilter.blendWithMask()
        blend.inputImage = treated
        blend.backgroundImage = image
        blend.maskImage = mask.cropped(to: extent)
        return (blend.outputImage ?? image).cropped(to: extent)
    }

    private static func dissolve(_ a: CIImage, _ b: CIImage, _ t: Double) -> CIImage {
        let d = CIFilter.dissolveTransition()
        d.inputImage = a
        d.targetImage = b
        d.time = Float(max(0, min(1, t)))
        return d.outputImage ?? b
    }

    // MARK: Faces

    /// Detects faces with landmarks. Runs on a reduced copy for speed and maps results back.
    static func detectFaces(in image: CIImage, maxSide: CGFloat = 640) -> [FaceGeometry] {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return [] }
        let s = min(1, maxSide / max(extent.width, extent.height))
        let small = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
        let size = CGSize(width: extent.width * s, height: extent.height * s)
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: small, orientation: .up, options: [:])
        do { try handler.perform([request]) } catch { return [] }
        let results = request.results ?? []
        return results.prefix(4).compactMap { obs -> FaceGeometry? in
            let box = VNImageRectForNormalizedRect(obs.boundingBox, Int(size.width), Int(size.height))
            func center(_ r: VNFaceLandmarkRegion2D?) -> CGPoint? {
                guard let pts = r?.pointsInImage(imageSize: size), !pts.isEmpty else { return nil }
                let sum = pts.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
                return CGPoint(x: sum.x / CGFloat(pts.count), y: sum.y / CGFloat(pts.count))
            }
            var l = center(obs.landmarks?.leftEye) ?? CGPoint(x: box.minX + box.width * 0.3, y: box.minY + box.height * 0.62)
            var r = center(obs.landmarks?.rightEye) ?? CGPoint(x: box.minX + box.width * 0.7, y: box.minY + box.height * 0.62)
            if l.x > r.x { swap(&l, &r) }
            let nose = center(obs.landmarks?.nose)
            let mouthPts = obs.landmarks?.outerLips?.pointsInImage(imageSize: size) ?? []
            let mouthC = center(obs.landmarks?.outerLips)
            let mouthW = mouthPts.map(\.x).max().map { ($0 - (mouthPts.map(\.x).min() ?? $0)) } ?? 0
            let geo = FaceGeometry(box: box, leftEye: l, rightEye: r, nose: nose, mouth: mouthC, mouthWidth: mouthW).scaled(1 / s)
            return FaceGeometry(box: geo.box.offsetBy(dx: extent.minX, dy: extent.minY),
                                leftEye: CGPoint(x: geo.leftEye.x + extent.minX, y: geo.leftEye.y + extent.minY),
                                rightEye: CGPoint(x: geo.rightEye.x + extent.minX, y: geo.rightEye.y + extent.minY),
                                nose: geo.nose.map { CGPoint(x: $0.x + extent.minX, y: $0.y + extent.minY) },
                                mouth: geo.mouth.map { CGPoint(x: $0.x + extent.minX, y: $0.y + extent.minY) },
                                mouthWidth: geo.mouthWidth)
        }
    }

    private static func place(_ sprite: CIImage, center: CGPoint, width: CGFloat, angle: CGFloat) -> CIImage {
        let w = sprite.extent.width, h = sprite.extent.height
        guard w > 0 else { return sprite }
        let s = width / w
        let t = CGAffineTransform(translationX: -w / 2, y: -h / 2)
            .concatenating(CGAffineTransform(scaleX: s, y: s))
            .concatenating(CGAffineTransform(rotationAngle: angle))
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
        return sprite.transformed(by: t)
    }

    private static func offset(_ p: CGPoint, _ v: CGPoint, _ k: CGFloat) -> CGPoint {
        CGPoint(x: p.x + v.x * k, y: p.y + v.y * k)
    }

    static func faceOverlay(_ effect: FaceEffect, faces: [FaceGeometry], over image: CIImage, intensity: Double = 0.75) -> CIImage {
        var out = image
        let cache = SpriteCache.shared
        for f in faces {
            let d = f.eyeDistance
            let a = f.angle
            let mid = f.eyeCenter
            let faceCenter = CGPoint(x: f.box.midX, y: f.box.midY)
            switch effect {
            case .warp, .bokeh, .bubbles:
                // warp is applied before the colour filter in `apply`; whole-frame overlays after it.
                break
            case .dog:
                let ears = NovaDrawnSprites.shared.sprite("dogEars")
                out = place(ears, center: offset(faceCenter, f.up, f.box.height * 0.58), width: f.box.width * 1.5, angle: a).composited(over: out)
                let muzzleCenter = f.nose.map { offset($0, f.up, -d * 0.42) } ?? offset(mid, f.up, -d * 0.95)
                out = place(NovaDrawnSprites.shared.sprite("dogMuzzle"), center: muzzleCenter, width: d * 1.75, angle: a).composited(over: out)
            case .cat:
                out = place(NovaDrawnSprites.shared.sprite("catEars"), center: offset(faceCenter, f.up, f.box.height * 0.6), width: f.box.width * 1.45, angle: a).composited(over: out)
                let noseC = f.nose ?? offset(mid, f.up, -d * 0.62)
                out = place(NovaDrawnSprites.shared.sprite("catMuzzle"), center: offset(noseC, f.up, -d * 0.28), width: d * 1.55, angle: a).composited(over: out)
            case .masquerade:
                out = place(NovaDrawnSprites.shared.sprite("masquerade"), center: offset(mid, f.up, d * 0.04), width: d * 2.7, angle: a).composited(over: out)
            case .superhero:
                out = place(NovaDrawnSprites.shared.sprite("superhero"), center: offset(mid, f.up, d * 0.04), width: d * 2.7, angle: a).composited(over: out)
            case .glitter:
                let spots: [(CGFloat, CGFloat, CGFloat)] = [(-0.55, 0.52, 0.3), (0.45, 0.62, -0.4), (-0.2, 0.78, 0.2), (0.65, 0.3, 0.5), (-0.68, 0.18, -0.3), (0.1, 0.45, 0.15), (-0.4, -0.15, 0.35), (0.55, -0.2, -0.2)]
                for (x, y, tilt) in spots {
                    let p = offset(offset(faceCenter, f.right, f.box.width * x), f.up, f.box.height * y)
                    out = place(cache.sprite("✨"), center: p, width: d * 0.3, angle: a + tilt * 0.4).composited(over: out)
                }
            case .makeup:
                // Intensity comes from the look slider (FilterLook.intensity), like filters/portrait.
                let k = CGFloat(max(0.05, min(1, intensity)))
                func blob(_ center: CGPoint, _ radius: CGFloat, _ color: CIColor) -> CIImage? {
                    let g = CIFilter.radialGradient()
                    g.center = center; g.radius0 = 0; g.radius1 = Float(radius)
                    g.color0 = color; g.color1 = CIColor(red: color.red, green: color.green, blue: color.blue, alpha: 0)
                    return g.outputImage?.cropped(to: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                }
                let cheekLine = offset(mid, f.up, -d * 0.55)
                for side: CGFloat in [-1, 1] {
                    let cheek = offset(cheekLine, f.right, side * d * 0.68)
                    if let b = blob(cheek, d * 0.42, CIColor(red: 1, green: 0.36, blue: 0.46, alpha: 0.5 * k)) { out = b.composited(over: out) }
                    let eye = offset(side < 0 ? f.leftEye : f.rightEye, f.up, d * 0.14)
                    if let s = blob(eye, d * 0.46, CIColor(red: 0.8, green: 0.3, blue: 0.85, alpha: 0.34 * k)) { out = s.composited(over: out) }
                }
                let lipCenter = f.mouth ?? offset(mid, f.up, -d * 1.12)
                let lipRadius = max(f.mouthWidth * 0.55, d * 0.3)
                if let lip = blob(lipCenter, lipRadius, CIColor(red: 0.92, green: 0.16, blue: 0.32, alpha: 0.6 * k)) { out = lip.composited(over: out) }
            case .none:
                break
            case .shades:
                out = place(cache.sprite("🕶️"), center: offset(mid, f.up, -d * 0.08), width: d * 2.5, angle: a).composited(over: out)
            case .crown:
                let c = offset(faceCenter, f.up, f.box.height * 0.78)
                out = place(cache.sprite("👑"), center: c, width: f.box.width * 0.95, angle: a).composited(over: out)
            case .hearts:
                let top = offset(faceCenter, f.up, f.box.height * 0.72)
                for (k, size, tilt) in [(-0.55, 0.30, 0.35), (0.0, 0.38, 0.0), (0.55, 0.30, -0.35)] as [(CGFloat, CGFloat, CGFloat)] {
                    let p = offset(offset(top, f.right, f.box.width * k), f.up, abs(k) > 0 ? -f.box.height * 0.08 : 0)
                    out = place(cache.sprite("💖"), center: p, width: f.box.width * size, angle: a + tilt).composited(over: out)
                }
            case .clown:
                let nose = f.nose ?? offset(mid, f.up, -d * 0.6)
                out = place(cache.sprite("🔴"), center: nose, width: d * 0.62, angle: a).composited(over: out)
            case .blush:
                let cheekLine = offset(mid, f.up, -d * 0.55)
                for side: CGFloat in [-1, 1] {
                    let p = offset(cheekLine, f.right, side * d * 0.68)
                    let radius = d * 0.36
                    let g = CIFilter.radialGradient()
                    g.center = p
                    g.radius0 = 0
                    g.radius1 = Float(radius)
                    g.color0 = CIColor(red: 1, green: 0.32, blue: 0.55, alpha: 0.5)
                    g.color1 = CIColor(red: 1, green: 0.32, blue: 0.55, alpha: 0)
                    if let blob = g.outputImage?.cropped(to: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)) {
                        out = blob.composited(over: out)
                    }
                }
            case .stars:
                let spots: [(CGFloat, CGFloat, CGFloat)] = [(-0.7, 0.45, 0.28), (0.72, 0.5, 0.22), (-0.45, 0.85, 0.2), (0.5, 0.88, 0.26)]
                for (x, y, size) in spots {
                    let p = offset(offset(faceCenter, f.right, f.box.width * x), f.up, f.box.height * y)
                    out = place(cache.sprite("✨"), center: p, width: f.box.width * size, angle: a).composited(over: out)
                }
            case .topHat:
                let c = offset(faceCenter, f.up, f.box.height * 0.86)
                out = place(cache.sprite("🎩"), center: c, width: f.box.width * 1.05, angle: a).composited(over: out)
            case .flowers:
                let top = offset(faceCenter, f.up, f.box.height * 0.5)
                for i in 0..<7 {
                    let t = (CGFloat(i) / 6 - 0.5) * 2.2   // -1.1 … 1.1 rad along the hairline arc
                    let p = offset(offset(top, f.right, sin(t) * f.box.width * 0.55), f.up, cos(t) * f.box.height * 0.22)
                    out = place(cache.sprite(i % 2 == 0 ? "🌸" : "🌼"), center: p, width: f.box.width * 0.24, angle: a - t * 0.4).composited(over: out)
                }
            case .heartEyes, .starEyes:
                let glyph = effect == .heartEyes ? "❤️" : "⭐️"
                for eye in [f.leftEye, f.rightEye] {
                    out = place(cache.sprite(glyph), center: eye, width: d * 0.78, angle: a).composited(over: out)
                }
            case .fire:
                let c = offset(faceCenter, f.up, f.box.height * 0.8)
                out = place(cache.sprite("🔥"), center: c, width: f.box.width * 0.9, angle: a).composited(over: out)
                for side: CGFloat in [-1, 1] {
                    let p = offset(offset(faceCenter, f.right, side * f.box.width * 0.48), f.up, f.box.height * 0.6)
                    out = place(cache.sprite("🔥"), center: p, width: f.box.width * 0.5, angle: a + side * -0.3).composited(over: out)
                }
            case .spotlight:
                // Darkens everything around the face; the light follows it.
                let r = max(f.box.width, f.box.height) * 1.05
                let g = CIFilter.radialGradient()
                g.center = faceCenter
                g.radius0 = Float(r * 0.55)
                g.radius1 = Float(r * 1.35)
                g.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
                g.color1 = CIColor(red: 0.01, green: 0.02, blue: 0.06, alpha: 0.72)
                if let shade = g.outputImage?.cropped(to: image.extent) { out = shade.composited(over: out) }
                let warm = CIFilter.radialGradient()
                warm.center = faceCenter
                warm.radius0 = 0
                warm.radius1 = Float(r * 0.8)
                warm.color0 = CIColor(red: 1, green: 0.9, blue: 0.7, alpha: 0.14)
                warm.color1 = CIColor(red: 1, green: 0.9, blue: 0.7, alpha: 0)
                if let glow = warm.outputImage?.cropped(to: image.extent) { out = glow.composited(over: out) }
            case .neonHalo:
                // A glowing cyan-to-pink ring framing the head.
                let r = max(f.box.width, f.box.height) * 0.78
                let c = offset(faceCenter, f.up, f.box.height * 0.08)
                for (inner, outer, color) in [(0.9, 1.0, CIColor(red: 0, green: 0.75, blue: 1, alpha: 0.85)),
                                              (1.0, 1.12, CIColor(red: 1, green: 0.18, blue: 0.65, alpha: 0.55))] as [(CGFloat, CGFloat, CIColor)] {
                    let ring = CIFilter.radialGradient()
                    ring.center = c
                    ring.radius0 = Float(r * inner)
                    ring.radius1 = Float(r * outer)
                    ring.color0 = color
                    ring.color1 = CIColor(red: color.red, green: color.green, blue: color.blue, alpha: 0)
                    let hole = CIFilter.radialGradient()
                    hole.center = c
                    hole.radius0 = Float(r * (inner - 0.04))
                    hole.radius1 = Float(r * inner)
                    hole.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
                    hole.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
                    let box = CGRect(x: c.x - r * outer, y: c.y - r * outer, width: r * outer * 2, height: r * outer * 2)
                    if let band = ring.outputImage, let mask = hole.outputImage {
                        let m = CIFilter.blendWithAlphaMask()
                        m.inputImage = band
                        m.backgroundImage = CIImage(color: .clear)
                        m.maskImage = mask
                        if let shaped = m.outputImage?.cropped(to: box) {
                            out = shaped.applyingGaussianBlur(sigma: Double(r * 0.02)).cropped(to: box).composited(over: out)
                        }
                    }
                }
            }
        }
        return out
    }

    // MARK: Photos

    /// Applies a look (and optional transparent overlay of stickers/text) to a still photo.
    static func renderPhoto(_ image: UIImage, look: FilterLook, overlay: UIImage? = nil, maxSide: CGFloat = 2048) -> UIImage {
        guard !look.isIdentity || overlay != nil else { return image }
        let upright = normalized(image, maxSide: maxSide)
        guard let cg = upright.cgImage else { return image }
        let source = CIImage(cgImage: cg)
        let faces = look.needsFaces ? detectFaces(in: source) : []
        var out = apply(look, to: source, faces: faces)
        if let overlay, let ocg = overlay.cgImage {
            let o = CIImage(cgImage: ocg)
            let fitted = o.transformed(by: CGAffineTransform(scaleX: source.extent.width / o.extent.width,
                                                             y: source.extent.height / o.extent.height))
            out = fitted.composited(over: out)
        }
        guard let result = context.createCGImage(out, from: source.extent) else { return image }
        return UIImage(cgImage: result)
    }

    /// Redraws the image upright (EXIF orientation applied, metadata dropped) at most `maxSide` pixels.
    static func normalized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, maxSide / max(size.width * image.scale, size.height * image.scale)) * image.scale
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    // MARK: Videos

    /// Orientation that undoes a track's preferred transform.
    private static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        if t.a == 0 && t.b == 1 && t.c == -1 && t.d == 0 { return .right }
        if t.a == 0 && t.b == -1 && t.c == 1 && t.d == 0 { return .left }
        if t.a == -1 && t.b == 0 && t.c == 0 && t.d == -1 { return .down }
        return .up
    }

    /// A Core Image video composition applying the look (and overlay) to every frame. Audio is untouched.
    static func videoComposition(for asset: AVAsset, look: FilterLook, overlay: UIImage?) async throws -> AVMutableVideoComposition {
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let transform = try await tracks.first?.load(.preferredTransform) ?? .identity
        let fix = orientation(for: transform)
        let overlayImage: CIImage? = overlay?.cgImage.map { CIImage(cgImage: $0) }
        let detector = FaceTracker()
        return try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            var img = request.sourceImage
            let render = request.renderSize
            let swapped = abs(img.extent.width - render.height) < 2 && abs(img.extent.height - render.width) < 2 && render.width != render.height
            if swapped && fix != .up {
                img = img.oriented(fix)
                img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
            }
            let faces = look.needsFaces ? detector.faces(for: img) : []
            var out = apply(look, to: img, faces: faces)
            if let o = overlayImage, o.extent.width > 0 {
                let fitted = o.transformed(by: CGAffineTransform(scaleX: img.extent.width / o.extent.width,
                                                                 y: img.extent.height / o.extent.height))
                    .transformed(by: CGAffineTransform(translationX: img.extent.minX, y: img.extent.minY))
                out = fitted.composited(over: out)
            }
            request.finish(with: out.cropped(to: img.extent), context: context)
        }
    }

    /// Exports a filtered copy of a video as H.264 MP4 (sound kept, location metadata removed).
    static func renderVideo(_ url: URL, look: FilterLook, overlay: UIImage?) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let composition = try await videoComposition(for: asset, look: look, overlay: overlay)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            throw NovaError("Impossible de préparer la vidéo.")
        }
        session.videoComposition = composition
        session.metadataItemFilter = AVMetadataItemFilter.forSharing()
        session.shouldOptimizeForNetworkUse = true
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("fx-\(UUID().uuidString).mp4")
        do {
            try await session.export(to: out, as: .mp4)
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        return out
    }
}

/// Person segmentation (VNGeneratePersonSegmentationRequest), throttled with a cached mask
/// re-fitted to every frame's extent. Returns nil when no person is found (sharp image kept).
nonisolated final class PortraitMaskTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var frame = 0
    private var cached: CIImage?

    func mask(for image: CIImage) -> CIImage? {
        let ext = image.extent
        guard ext.width > 0, ext.height > 0 else { return nil }
        func fitted(_ m: CIImage) -> CIImage {
            let sx = ext.width / max(m.extent.width, 1), sy = ext.height / max(m.extent.height, 1)
            return m.transformed(by: CGAffineTransform(translationX: -m.extent.minX, y: -m.extent.minY))
                .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                .transformed(by: CGAffineTransform(translationX: ext.minX, y: ext.minY))
                .cropped(to: ext)
        }
        lock.lock(); frame += 1; let run = frame % 3 == 1; let previous = cached; lock.unlock()
        if !run, let previous { return fitted(previous) }
        // Segment a reduced copy for speed; the mask is scaled back up (soft edges hide it).
        let side = max(ext.width, ext.height)
        let small = side > 960 ? image.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))
            .transformed(by: CGAffineTransform(scaleX: 960 / side, y: 960 / side)) : image
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .fast
        let handler = VNImageRequestHandler(ciImage: small, orientation: .up, options: [:])
        do { try handler.perform([request]) } catch { return previous.map(fitted) }
        guard let buffer = request.results?.first?.pixelBuffer else { return previous.map(fitted) }
        let unit = max(ext.width, ext.height) / 1080
        let mask = fitted(CIImage(cvPixelBuffer: buffer)).applyingGaussianBlur(sigma: max(0.5, 1.5 * unit)).cropped(to: ext)
        lock.lock(); cached = mask; lock.unlock()
        return mask
    }
}

/// Whole-frame fun overlays; wired by the camera module pass.
nonisolated func novaOverlayStub() {}

/// Detects faces on every other frame and reuses the last result in between (keeps exports fast).
nonisolated final class FaceTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var frame = 0
    private var last: [FaceGeometry] = []

    func faces(for image: CIImage, every: Int = 2, maxSide: CGFloat = 480) -> [FaceGeometry] {
        lock.lock()
        frame += 1
        let run = frame % every == 1 || every <= 1
        let cached = last
        lock.unlock()
        guard run else { return cached }
        let found = NovaImaging.detectFaces(in: image, maxSide: maxSide)
        lock.lock()
        last = found
        lock.unlock()
        return found
    }

    func reset() {
        lock.lock(); last = []; frame = 0; lock.unlock()
    }
}
