import SwiftUI
import Foundation

// MARK: - Rules (mirror of backend/functions/games/cards.ts)

nonisolated enum CardGameType: String, Sendable {
    case crazyEights = "crazy_eights"
    case novaColor = "novacolor"
}

/// Cards are short strings, exactly as on the server:
/// - 8 américain: rank + suit ("10S", "QD", "8H"), suits S H D C.
/// - Nova Color: color + value ("C7", "PS" skip, "MR" reverse, "AD" +2), colors C P M A; wilds "W" and "W4".
nonisolated enum CardRules {
    static let suits = ["S", "H", "D", "C"]
    static let ranks = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
    static let novaColors = ["C", "P", "M", "A"]
    static let novaValues = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "S", "R", "D"]

    static func deck(_ g: CardGameType) -> [String] {
        var out: [String] = []
        if g == .crazyEights {
            for s in suits { for r in ranks { out.append(r + s) } }
            return out
        }
        for c in novaColors {
            out.append(c + "0")
            for v in novaValues.dropFirst() { out.append(c + v); out.append(c + v) }
        }
        for _ in 0..<4 { out.append("W"); out.append("W4") }
        return out
    }

    static func colorChoices(_ g: CardGameType) -> [String] { g == .crazyEights ? suits : novaColors }

    static func rank(_ g: CardGameType, _ c: String) -> String {
        if g == .crazyEights { return String(c.dropLast()) }
        return c.hasPrefix("W") ? c : String(c.dropFirst())
    }

    /// Suit or color; "" for a Nova wild.
    static func color(_ g: CardGameType, _ c: String) -> String {
        if g == .crazyEights { return String(c.suffix(1)) }
        return c.hasPrefix("W") ? "" : String(c.prefix(1))
    }

    static func isWild(_ g: CardGameType, _ c: String) -> Bool {
        g == .crazyEights ? rank(g, c) == "8" : c.hasPrefix("W")
    }

    static func canPlay(_ g: CardGameType, _ c: String, top: String, color active: String) -> Bool {
        if isWild(g, c) { return true }
        if color(g, c) == active { return true }
        if g == .novaColor && top.hasPrefix("W") { return false }
        return rank(g, c) == rank(g, top)
    }

    static func playable(_ g: CardGameType, _ hand: [String], top: String, color: String) -> [String] {
        hand.filter { canPlay(g, $0, top: top, color: color) }
    }

    static func points(_ g: CardGameType, _ c: String) -> Int {
        let r = rank(g, c)
        if g == .crazyEights {
            switch r {
            case "8": return 50
            case "A": return 1
            case "J", "Q", "K": return 10
            default: return Int(r) ?? 0
            }
        }
        switch r {
        case "W", "W4": return 50
        case "S", "R", "D": return 20
        default: return Int(r) ?? 0
        }
    }

    static func handPoints(_ g: CardGameType, _ hand: [String]) -> Int { hand.reduce(0) { $0 + points(g, $1) } }

    static func handSize(_ g: CardGameType, players: Int) -> Int { g == .crazyEights && players > 2 ? 5 : 7 }

    static func goodOpener(_ g: CardGameType, _ c: String) -> Bool {
        if g == .crazyEights { return rank(g, c) != "8" }
        return !c.hasPrefix("W") && Int(rank(g, c)) != nil
    }

    /// Sort a hand for display: by color then rank, wilds last.
    static func sorted(_ g: CardGameType, _ hand: [String]) -> [String] {
        let colors = colorChoices(g)
        let order = g == .crazyEights ? ranks : novaValues
        func key(_ c: String) -> (Int, Int) {
            if g == .novaColor && c.hasPrefix("W") { return (9, c == "W" ? 0 : 1) }
            return (colors.firstIndex(of: color(g, c)) ?? 8, order.firstIndex(of: rank(g, c)) ?? 0)
        }
        return hand.sorted { key($0) < key($1) }
    }

    static func rules(_ g: CardGameType) -> [String] {
        switch g {
        case .crazyEights:
            return [
                "Chaque joueur reçoit 7 cartes (5 à partir de 3 joueurs). Une carte est retournée au centre.",
                "À votre tour, posez une carte de la même couleur (pique, cœur, carreau, trèfle) ou de la même valeur que celle du dessus.",
                "Le 8 se pose sur n'importe quelle carte : vous choisissez alors la couleur que le suivant doit jouer.",
                "Vous ne pouvez pas jouer ? Piochez une carte : si elle convient, vous pouvez la poser ; sinon votre tour passe.",
                "Le premier qui vide sa main marque les points des cartes restées chez les autres : 8 = 50, figures = 10, as = 1, autres = leur valeur.",
                "La partie se gagne en atteignant l'objectif choisi (100 ou 200 points)."
            ]
        case .novaColor:
            return [
                "108 cartes en 4 couleurs néon (cyan, rose, menthe, ambre). Chaque joueur reçoit 7 cartes.",
                "Posez une carte de la même couleur ou du même chiffre / symbole que celle du dessus.",
                "Passe : le joueur suivant saute son tour. Inversion : le sens du jeu change (à 2 joueurs, vous rejouez). +2 : le suivant pioche 2 cartes et passe son tour.",
                "Joker : se pose sur tout, vous choisissez la couleur. Joker +4 : pareil, et le suivant pioche 4 cartes et passe son tour.",
                "Vous ne pouvez pas jouer ? Piochez une carte : posez-la si elle convient, sinon votre tour passe. Les +2 et +4 ne se cumulent pas.",
                "Le premier qui vide sa main marque les points des autres : chiffres = leur valeur, Passe / Inversion / +2 = 20, jokers = 50. Objectif : 100, 200 ou 300 points."
            ]
        }
    }
}

extension GameKind {
    var cardType: CardGameType? {
        switch self {
        case .crazyEights: .crazyEights
        case .novaColor: .novaColor
        default: nil
        }
    }
}

// MARK: - Style

enum CardStyle {
    static func tint(_ g: CardGameType, _ key: String) -> Color {
        switch g {
        case .crazyEights: (key == "H" || key == "D") ? Nova.pink : Nova.cyan
        case .novaColor:
            switch key {
            case "C": Nova.cyan
            case "P": Nova.pink
            case "M": Nova.mint
            case "A": Nova.amber
            default: Nova.violet
            }
        }
    }

    static func colorName(_ g: CardGameType, _ key: String) -> String {
        switch g {
        case .crazyEights: ["S": "Pique", "H": "Cœur", "D": "Carreau", "C": "Trèfle"][key] ?? ""
        case .novaColor: ["C": "Cyan", "P": "Rose", "M": "Menthe", "A": "Ambre"][key] ?? ""
        }
    }

    static func suitSymbol(_ key: String) -> String {
        switch key {
        case "S": "suit.spade.fill"
        case "H": "suit.heart.fill"
        case "D": "suit.diamond.fill"
        default: "suit.club.fill"
        }
    }

    static func label(_ g: CardGameType, _ c: String) -> String {
        let r = CardRules.rank(g, c)
        if g == .crazyEights {
            let name = ["A": "As", "J": "Valet", "Q": "Dame", "K": "Roi"][r] ?? r
            return "\(name) de \(colorName(g, CardRules.color(g, c)).lowercased())"
        }
        switch r {
        case "W": return "Joker"
        case "W4": return "Joker +4"
        case "S": return "Passe \(colorName(g, CardRules.color(g, c)).lowercased())"
        case "R": return "Inversion \(colorName(g, CardRules.color(g, c)).lowercased())"
        case "D": return "+2 \(colorName(g, CardRules.color(g, c)).lowercased())"
        default: return "\(colorName(g, CardRules.color(g, c))) \(r)"
        }
    }

    static func cornerRank(_ g: CardGameType, _ c: String) -> String {
        let r = CardRules.rank(g, c)
        if g == .crazyEights { return ["J": "V", "Q": "D", "K": "R"][r] ?? r }
        switch r {
        case "D": return "+2"
        case "W4": return "+4"
        case "W", "S", "R": return ""
        default: return r
        }
    }
}

// MARK: - Card views

struct PlayingCardView: View {
    let game: CardGameType
    let card: String?           // nil = face down
    var width: CGFloat = 58
    var selected = false
    var dimmed = false

    private var height: CGFloat { width * 1.45 }
    private var radius: CGFloat { width * 0.16 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let card { face(card) } else { back }
            // Card stock grain.
            if width >= 40 { GameGrain(opacity: 0.05) }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .specularSheen(radius: radius, strength: selected ? 0.34 : 0.24)
        // Gilded inner border, then the outer edge.
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), glow.opacity(0.35), .white.opacity(0.15)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(0.6, width * 0.012))
            .padding(width * 0.045))
        .overlay(shape.strokeBorder(selected ? Color.white : Color.white.opacity(0.2), lineWidth: selected ? 2 : 1))
        // Card thickness.
        .background(shape.fill(Color(red: 0.75, green: 0.78, blue: 0.9)).offset(x: 0.6, y: max(1, width * 0.025)))
        .background(shape.fill(Color.black.opacity(0.35)).offset(y: max(1.6, width * 0.045)))
        .shadow(color: glow.opacity(selected ? 0.8 : 0.35), radius: selected ? 12 : 5, y: 2)
        .shadow(color: .black.opacity(0.45), radius: 3, y: 3)
        .saturation(dimmed ? 0.35 : 1)
        .opacity(dimmed ? 0.55 : 1)
    }

    private var glow: Color {
        guard let card else { return Nova.violet }
        if CardRules.isWild(game, card) { return Nova.violet }
        return CardStyle.tint(game, CardRules.color(game, card))
    }

    private var back: some View {
        ZStack {
            LinearGradient(colors: [Nova.violet, Nova.blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            CardBackPattern()
            RadialGradient(colors: [Nova.cyan.opacity(0.35), .clear], center: .center, startRadius: 1, endRadius: width * 0.6)
            RoundedRectangle(cornerRadius: radius * 0.7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                .padding(width * 0.08)
            Text("N").font(.system(size: width * 0.42, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: Nova.cyan, radius: 6)
        }
    }

    @ViewBuilder private func face(_ c: String) -> some View {
        if game == .crazyEights { eightsFace(c) } else { novaFace(c) }
    }

    private func eightsFace(_ c: String) -> some View {
        let suit = CardRules.color(game, c)
        let tint = CardStyle.tint(game, suit)
        let isEight = CardRules.rank(game, c) == "8"
        return ZStack {
            LinearGradient(colors: [Color(red: 0.09, green: 0.11, blue: 0.22), Nova.surface], startPoint: .top, endPoint: .bottom)
            if isEight {
                RadialGradient(colors: [Nova.violet.opacity(0.55), .clear], center: .center, startRadius: 2, endRadius: width * 0.7)
            }
            Image(systemName: CardStyle.suitSymbol(suit))
                .font(.system(size: width * 0.42))
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.8), radius: 6)
            VStack(spacing: 0) {
                Text(CardStyle.cornerRank(game, c)).font(.system(size: width * 0.26, weight: .heavy, design: .rounded))
                Image(systemName: CardStyle.suitSymbol(suit)).font(.system(size: width * 0.15))
            }
            .foregroundStyle(isEight ? .white : tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(width * 0.08)
            Text(CardStyle.cornerRank(game, c)).font(.system(size: width * 0.2, weight: .heavy, design: .rounded))
                .foregroundStyle(tint.opacity(0.7))
                .rotationEffect(.degrees(180))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(width * 0.09)
        }
    }

    private func novaFace(_ c: String) -> some View {
        let wild = c.hasPrefix("W")
        let tint = CardStyle.tint(game, CardRules.color(game, c))
        let r = CardRules.rank(game, c)
        return ZStack {
            if wild {
                AngularGradient(colors: [Nova.cyan, Nova.pink, Nova.amber, Nova.mint, Nova.cyan], center: .center)
                Color.black.opacity(0.25)
            } else {
                LinearGradient(colors: [tint, tint.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            Ellipse()
                .fill(wild ? Color.black.opacity(0.85) : Color.white.opacity(0.92))
                .frame(width: width * 0.78, height: height * 0.62)
                .rotationEffect(.degrees(-24))
            symbol(r, color: wild ? .white : tint, size: width * 0.42)
            Text(CardStyle.cornerRank(game, c))
                .font(.system(size: width * 0.2, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(width * 0.09)
        }
    }

    @ViewBuilder private func symbol(_ r: String, color: Color, size: CGFloat) -> some View {
        Group {
            switch r {
            case "S": Image(systemName: "nosign").font(.system(size: size * 0.8, weight: .bold))
            case "R": Image(systemName: "arrow.left.arrow.right").font(.system(size: size * 0.7, weight: .heavy))
            case "D": Text("+2").font(.system(size: size * 0.8, weight: .black, design: .rounded))
            case "W": Image(systemName: "sparkles").font(.system(size: size * 0.8, weight: .bold))
            case "W4": Text("+4").font(.system(size: size * 0.8, weight: .black, design: .rounded))
            default: Text(r).font(.system(size: size, weight: .black, design: .rounded))
            }
        }
        .foregroundStyle(color)
        .shadow(color: color.opacity(0.4), radius: 3)
    }
}

/// The player's hand as an overlapping fan; playable cards are lifted when it is their turn.
struct CardHandView: View {
    let game: CardGameType
    let hand: [String]
    let playable: Set<String>
    let active: Bool
    @Binding var selected: Int?
    let onPlay: (String) -> Void
    /// Staggered entrance when the hand is dealt (solo only; frozen under Reduce Motion).
    var dealStagger = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dealt = false
    private var dealActive: Bool { dealStagger && !reduceMotion }

    var body: some View {
        let cards = CardRules.sorted(game, hand)
        let width: CGFloat = cards.count > 10 ? 54 : 62
        let overlap: CGFloat = cards.count > 7 ? -width * 0.45 : -width * 0.25
        let mid = Double(cards.count - 1) / 2
        let spread = min(3.2, 26 / Double(max(cards.count, 1)))
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: overlap) {
                ForEach(Array(cards.enumerated()), id: \.offset) { i, c in
                    let ok = active && playable.contains(c)
                    let isSel = selected == i && ok
                    let d = Double(i) - mid
                    PlayingCardView(game: game, card: c, width: width, selected: isSel, dimmed: active && !ok)
                        .opacity(dealActive && !dealt ? 0 : 1)
                        .scaleEffect(dealActive && !dealt ? 0.65 : 1)
                        // Fan: cards tilt around the bottom and follow a gentle arc; the selected one stands up in 3D.
                        .rotation3DEffect(.degrees(isSel ? -14 : 0), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.6)
                        .rotationEffect(.degrees(isSel ? 0 : d * spread), anchor: .bottom)
                        .offset(y: (isSel ? -26 : ok ? -10 : 0) + CGFloat(abs(d) * abs(d)) * 0.6 + (dealActive && !dealt ? -120 : 0))
                        .animation(dealActive ? .spring(response: 0.38, dampingFraction: 0.78).delay(Double(i) * 0.05) : nil, value: dealt)
                        .zIndex(isSel ? 100 : Double(i))
                        .transition(.asymmetric(insertion: .offset(y: -140).combined(with: .scale(scale: 0.6)).combined(with: .opacity),
                                                removal: .offset(y: -60).combined(with: .opacity)))
                        .onTapGesture {
                            guard ok else { if active { GameFeedback.error() }; return }
                            if isSel { onPlay(c) } else { GameFeedback.tap(); selected = i }
                        }
                        .accessibilityLabel(CardStyle.label(game, c))
                        .accessibilityAddTraits(ok ? .isButton : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 30)
            .padding(.bottom, 6)
            .frame(minWidth: UIScreen.main.bounds.width)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: cards)
        }
        .onAppear { dealt = true }
    }

    /// The card at the selected index, in display order.
    static func card(at i: Int?, game: CardGameType, hand: [String]) -> String? {
        guard let i else { return nil }
        let cards = CardRules.sorted(game, hand)
        return cards.indices.contains(i) ? cards[i] : nil
    }
}

/// Guilloché-style pattern for card backs.
private struct CardBackPattern: View, Equatable {
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var rings = Path()
            var r: CGFloat = 4
            while r < max(size.width, size.height) {
                rings.addEllipse(in: CGRect(x: c.x - r, y: c.y - r * 1.3, width: r * 2, height: r * 2.6))
                r += 4.5
            }
            ctx.stroke(rings, with: .color(.white.opacity(0.1)), lineWidth: 0.8)
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

/// Draw pile, top card with the active color halo, and direction for Nova Color.
struct CardTableView: View {
    let game: CardGameType
    let top: String
    let color: String
    let pileCount: Int
    let dir: Int
    let canDraw: Bool
    let onDraw: () -> Void

    @State private var spin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tableKind: GameKind { game == .crazyEights ? .crazyEights : .novaColor }

    var body: some View {
        let tint = CardStyle.tint(game, color)
        HStack(spacing: 34) {
            Button {
                guard canDraw else { return }
                onDraw()
            } label: {
                ZStack {
                    ForEach(0..<3, id: \.self) { i in
                        PlayingCardView(game: game, card: nil, width: 72)
                            .offset(x: CGFloat(i) * 2, y: CGFloat(-i) * 2)
                            .opacity(pileCount > i ? 1 : 0.15)
                    }
                    if canDraw {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(Nova.amber, lineWidth: 2)
                            .frame(width: 76, height: 108)
                            .shadow(color: Nova.amber, radius: 8)
                    }
                }
                .overlay(alignment: .bottom) {
                    Text("\(pileCount)").font(.caption2.weight(.heavy).monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Nova.bg.opacity(0.85), in: Capsule())
                        .foregroundStyle(.white).offset(y: 12)
                }
            }
            .buttonStyle(PressableStyle())
            .disabled(!canDraw)
            .accessibilityLabel("Pioche, \(pileCount) cartes")

            ZStack {
                Circle().fill(RadialGradient(colors: [tint.opacity(0.55), .clear], center: .center, startRadius: 4, endRadius: 90))
                    .frame(width: 180, height: 180)
                if game == .novaColor {
                    Circle().trim(from: 0.05, to: 0.42)
                        .stroke(tint.opacity(0.8), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: 146, height: 146)
                        .overlay(alignment: .top) {
                            Image(systemName: dir == -1 ? "arrowtriangle.left.fill" : "arrowtriangle.right.fill")
                                .font(.system(size: 10)).foregroundStyle(tint).offset(y: -5)
                        }
                        .rotationEffect(.degrees(spin && !reduceMotion ? 360 * Double(dir == -1 ? -1 : 1) : 0))
                        .animation(reduceMotion ? nil : .linear(duration: 9).repeatForever(autoreverses: false), value: spin)
                }
                PlayingCardView(game: game, card: top, width: 84)
                    .rotation3DEffect(.degrees(8), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                    .id(top)
                    .transition(.asymmetric(insertion: .offset(y: 160).combined(with: .scale(scale: 1.3)).combined(with: .opacity),
                                            removal: .opacity.animation(.easeOut(duration: 0.15).delay(0.2))))
            }
            .frame(width: 150, height: 150)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: top)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                if game == .crazyEights {
                    Image(systemName: CardStyle.suitSymbol(color))
                }
                Text(CardStyle.colorName(game, color))
            }
            .font(.caption.weight(.bold)).foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(tint.opacity(0.14), in: Capsule())
            .offset(y: 34)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 30)
        // Felt table (8 américain) / neon glass (Nova Color), drawn from the game's theme.
        .themedBoard(tableKind, radius: 22, depth: 6)
        .onAppear { spin = true }
    }
}

/// Color or suit picker shown after a wild (8 / Joker).
struct CardColorPicker: View {
    let game: CardGameType
    let onPick: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(game == .crazyEights ? "Choisissez la couleur" : "Choisissez la couleur néon")
                .font(.headline).foregroundStyle(.white)
            HStack(spacing: 10) {
                ForEach(CardRules.colorChoices(game), id: \.self) { k in
                    let tint = CardStyle.tint(game, k)
                    Button {
                        GameFeedback.success()
                        onPick(k)
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle().fill(game == .novaColor ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.16))).frame(width: 52, height: 52)
                                if game == .crazyEights {
                                    Image(systemName: CardStyle.suitSymbol(k)).font(.title2).foregroundStyle(tint)
                                }
                            }
                            .shadow(color: tint.opacity(0.7), radius: 8)
                            Text(CardStyle.colorName(game, k)).font(.caption.weight(.semibold)).foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            Button("Annuler", action: onCancel).font(.subheadline.weight(.semibold)).foregroundStyle(Nova.secondary)
        }
        .padding(20).glass(24, glow: true).padding(.horizontal, 20)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}

/// Rules list, shown before playing and from the "?" button.
struct CardRulesView: View {
    let game: CardGameType
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(CardRules.rules(game).enumerated()), id: \.offset) { i, line in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)").font(.caption.weight(.heavy)).foregroundStyle(Nova.bg)
                        .frame(width: 20, height: 20).background(Nova.cyan, in: Circle())
                    Text(line).font(.subheadline).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct CardRulesSheet: View {
    let game: CardGameType
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        PlayingCardView(game: game, card: game == .crazyEights ? "8H" : "W4", width: 46)
                        PlayingCardView(game: game, card: game == .crazyEights ? "KS" : "C7", width: 46)
                        PlayingCardView(game: game, card: game == .crazyEights ? "QD" : "PR", width: 46)
                    }
                    CardRulesView(game: game)
                }
                .padding(20)
            }
            .background(Nova.bg.ignoresSafeArea())
            .navigationTitle(game == .crazyEights ? "8 américain" : "Nova Color")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

/// Small "+1 card" badge for a player on their last card.
private struct LastCardBadge: View {
    var body: some View {
        Text("DERNIÈRE").font(.system(size: 9, weight: .heavy)).tracking(0.6)
            .foregroundStyle(Nova.bg)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Nova.pink, in: Capsule())
            .shadow(color: Nova.pink, radius: 6)
    }
}

private struct CardSeat: View {
    let name: String
    let count: Int
    let color: Color
    let active: Bool
    let score: Int
    var body: some View {
        DominoSeatChip(name: name, count: count, color: color, active: active, score: score)
            .overlay(alignment: .top) { if count == 1 { LastCardBadge().offset(y: -8) } }
    }
}

// MARK: - Solo against computer players

struct CardGameView: View {
    let launch: GameLaunch

    @State private var hands: [[String]] = []
    @State private var pile: [String] = []
    @State private var discard: [String] = []
    @State private var top = ""
    @State private var color = ""
    @State private var turn = 0
    @State private var dir = 1
    @State private var drawn = false
    @State private var passes = 0
    @State private var scores: [Int] = []
    @State private var handNo = 0
    @State private var selected: Int?
    @State private var pendingWild: String?
    @State private var roundText: String?
    @State private var over = false
    @State private var log = ""
    @State private var aiTask: Task<Void, Never>?
    @State private var started = false
    @State private var showRules = false
    @State private var dealTick = 0

    private var game: CardGameType { launch.kind.cardType ?? .crazyEights }
    private var n: Int { max(2, min(4, launch.players)) }
    private var target: Int { game == .crazyEights ? launch.settings.crazyTarget : launch.settings.novaTarget }
    private let names = ["Vous", "Nova", "Pixel", "Orbit"]
    private var myTurn: Bool { turn == 0 && roundText == nil && !over }
    private var myHand: [String] { hands.first ?? [] }
    private var myPlayable: [String] { CardRules.playable(game, myHand, top: top, color: color) }

    var body: some View {
        GameScreen(title: launch.kind.title, kind: launch.kind, onRestart: newMatch) {
            ZStack {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        ForEach(1..<n, id: \.self) { i in
                            CardSeat(name: names[i], count: hands.indices.contains(i) ? hands[i].count : 0,
                                     color: boardGamePlayerColors[i], active: turn == i && roundText == nil,
                                     score: scores.indices.contains(i) ? scores[i] : 0)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    HStack {
                        Button { showRules = true } label: {
                            Label("Règles", systemImage: "questionmark.circle.fill").font(.caption.weight(.bold))
                        }
                        .foregroundStyle(Nova.cyan)
                        Spacer()
                        Text("Objectif \(target)").font(.caption.weight(.bold)).foregroundStyle(Nova.amber)
                    }
                    .padding(.horizontal, 18)
                    Spacer(minLength: 0)
                    if !top.isEmpty {
                        CardTableView(game: game, top: top, color: color, pileCount: pile.count + max(0, discard.count - 1), dir: dir,
                                      canDraw: myTurn && !drawn && myPlayable.isEmpty && !(pile.isEmpty && discard.count <= 1)) {
                            draw(0)
                        }
                    }
                    Text(log).font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary).frame(height: 20)
                        .contentTransition(.opacity).padding(.top, 4)
                    Spacer(minLength: 0)
                    controls.padding(.horizontal, 14)
                    HStack {
                        ScorePill(label: "Vous", value: "\(scores.first ?? 0)", highlight: myTurn)
                        Spacer()
                        Text(myTurn ? "À vous de jouer" : roundText == nil ? "\(names[min(turn, 3)]) réfléchit…" : "")
                            .font(.subheadline.weight(.bold)).foregroundStyle(myTurn ? Nova.amber : Nova.secondary)
                    }
                    .padding(.horizontal, 16)
                    CardHandView(game: game, hand: myHand, playable: Set(myPlayable), active: myTurn && pendingWild == nil,
                                 selected: $selected, onPlay: { tryPlay($0) }, dealStagger: true)
                        .id(dealTick)
                        .padding(.bottom, 6)
                }
                if let pendingWild {
                    Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { self.pendingWild = nil }
                    CardColorPicker(game: game) { k in
                        self.pendingWild = nil
                        play(0, pendingWild, color: k)
                    } onCancel: { self.pendingWild = nil }
                }
                if let roundText, !over { roundCard(roundText) }
                if over {
                    let won = (scores.first ?? 0) >= target && scores.first == scores.max()
                    GameOverCard(title: won ? "Victoire !" : "\(names[scores.indices.max { scores[$0] < scores[$1] } ?? 1]) gagne",
                                 subtitle: (0..<n).map { "\(names[$0]) \(scores[$0])" }.joined(separator: " · "),
                                 kind: launch.kind, onReplay: newMatch)
                }
            }
            .animation(.easeOut(duration: 0.25), value: roundText)
            .animation(.easeOut(duration: 0.25), value: over)
            .animation(.easeOut(duration: 0.2), value: pendingWild)
        }
        .sheet(isPresented: $showRules) { CardRulesSheet(game: game) }
        .onAppear { if !started { started = true; newMatch() } }
        .onDisappear { aiTask?.cancel() }
    }

    @ViewBuilder private var controls: some View {
        if myTurn {
            if let c = CardHandView.card(at: selected, game: game, hand: myHand), myPlayable.contains(c) {
                GradientButton(title: "Jouer · \(CardStyle.label(game, c))") { tryPlay(c) }
            } else if drawn {
                GradientButton(title: "Garder la carte et passer") { pass(0) }
            } else if myPlayable.isEmpty {
                let empty = pile.isEmpty && discard.count <= 1
                GradientButton(title: empty ? "Passer" : "Piocher") { if empty { pass(0) } else { draw(0) } }
            } else {
                Text("Touchez une carte surélevée, puis encore pour la jouer").font(.footnote).foregroundStyle(Nova.secondary).frame(height: 44)
            }
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private func roundCard(_ text: String) -> some View {
        VStack(spacing: 12) {
            Text("Fin de la manche").font(.title2.weight(.heavy)).foregroundStyle(Nova.amber)
            Text(text).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
            ForEach(0..<n, id: \.self) { i in
                HStack(spacing: -10) {
                    Text(names[i]).font(.caption.weight(.bold)).foregroundStyle(boardGamePlayerColors[i])
                        .frame(width: 58, alignment: .leading)
                    ForEach(Array(hands[i].prefix(9).enumerated()), id: \.offset) { _, c in PlayingCardView(game: game, card: c, width: 26) }
                    Spacer(minLength: 12)
                    Text("\(scores[i])").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                }
            }
            GradientButton(title: scores.contains { $0 >= target } ? "Voir le résultat" : "Manche suivante") { nextRound() }
        }
        .padding(22).glass(26, glow: true).padding(24)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }

    // Flow

    private func newMatch() {
        aiTask?.cancel()
        scores = Array(repeating: 0, count: n)
        handNo = 0
        over = false
        deal()
    }

    private func deal() {
        handNo += 1
        var deck = CardRules.deck(game).shuffled()
        let size = CardRules.handSize(game, players: n)
        hands = (0..<n).map { Array(deck[($0 * size)..<($0 * size + size)]) }
        deck.removeFirst(n * size)
        let idx = deck.firstIndex { CardRules.goodOpener(game, $0) } ?? 0
        top = deck.remove(at: idx)
        color = CardRules.color(game, top)
        discard = [top]
        pile = deck
        dir = 1
        drawn = false
        passes = 0
        selected = nil
        pendingWild = nil
        roundText = nil
        turn = (handNo - 1) % n
        log = turn == 0 ? "Vous commencez" : "\(names[turn]) commence"
        dealTick += 1
        GameFeedback.deal()
        scheduleAI()
    }

    private func nextRound() {
        if scores.contains(where: { $0 >= target }) { over = true; return }
        deal()
    }

    private func nextIndex(_ from: Int, steps: Int = 1) -> Int {
        ((from + dir * steps) % n + n) % n
    }

    private func takeCard() -> String? {
        if pile.isEmpty, discard.count > 1 {
            let keep = discard.removeLast()
            pile = discard.shuffled()
            discard = [keep]
        }
        return pile.popLast()
    }

    private func tryPlay(_ c: String) {
        guard myTurn, myPlayable.contains(c) else { GameFeedback.error(); return }
        if CardRules.isWild(game, c) { pendingWild = c; return }
        play(0, c, color: nil)
    }

    private func play(_ p: Int, _ c: String, color chosen: String?) {
        guard let i = hands[p].firstIndex(of: c), CardRules.canPlay(game, c, top: top, color: color) else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            hands[p].remove(at: i)
            top = c
            discard.append(c)
            color = CardRules.isWild(game, c) ? (chosen ?? CardRules.colorChoices(game)[0]) : CardRules.color(game, c)
        }
        selected = nil
        drawn = false
        passes = 0
        var text = "\(names[p]) \(p == 0 ? "posez" : "pose") \(CardStyle.label(game, c))"
        if CardRules.isWild(game, c) { text += " → \(CardStyle.colorName(game, color))" }
        GameFeedback.drop()
        if hands[p].isEmpty { log = text; endRound(winner: p, blocked: false); return }
        var skip = 0
        if game == .novaColor {
            switch CardRules.rank(game, c) {
            case "R":
                dir = -dir
                if n == 2 { skip = 1 }
                text += " · sens inversé"
            case "S":
                skip = 1
                text += " · \(names[nextIndex(turn)]) passe"
            case "D", "W4":
                let victim = nextIndex(turn)
                var drew = 0
                for _ in 0..<(c == "W4" ? 4 : 2) { if let d = takeCard() { hands[victim].append(d); drew += 1 } }
                skip = 1
                text += " · \(names[victim]) pioche \(drew)"
                if victim == 0 { GameFeedback.error() }
            default: break
            }
        }
        log = text
        turn = nextIndex(turn, steps: 1 + skip)
        scheduleAI()
    }

    private func draw(_ p: Int) {
        guard !drawn, let c = takeCard() else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { hands[p].append(c) }
        passes = 0
        if p == 0 { GameFeedback.tap() }
        if CardRules.canPlay(game, c, top: top, color: color) {
            drawn = true
            log = p == 0 ? "Vous piochez : \(CardStyle.label(game, c)), jouable !" : "\(names[p]) pioche"
            if p == 0 {
                selected = CardRules.sorted(game, hands[0]).firstIndex(of: c)
            }
        } else {
            log = p == 0 ? "Vous piochez \(CardStyle.label(game, c)) · tour passé" : "\(names[p]) pioche et passe"
            turn = nextIndex(turn)
            scheduleAI()
        }
    }

    private func pass(_ p: Int) {
        if !drawn {
            passes += 1
            if passes >= n { log = "Personne ne peut jouer"; endRound(winner: nil, blocked: true); return }
        }
        drawn = false
        selected = nil
        log = "\(names[p]) \(p == 0 ? "passez" : "passe")"
        turn = nextIndex(turn)
        scheduleAI()
    }

    private func endRound(winner: Int?, blocked: Bool) {
        aiTask?.cancel()
        var w = winner
        if w == nil {
            let totals = hands.map { CardRules.handPoints(game, $0) }
            let low = totals.min() ?? 0
            let ws = totals.indices.filter { totals[$0] == low }
            w = ws.count == 1 ? ws[0] : nil
        }
        guard let w else {
            roundText = "Manche bloquée, égalité : personne ne marque."
            return
        }
        let pts = hands.indices.filter { $0 != w }.reduce(0) { $0 + CardRules.handPoints(game, hands[$1]) }
        scores[w] += pts
        roundText = (blocked ? "Manche bloquée. " : "") + (w == 0 ? "Vous marquez \(pts) points." : "\(names[w]) marque \(pts) points.")
        if w == 0 { GameFeedback.success() } else { GameFeedback.error() }
        if scores[w] >= target, w == 0 {
            GameCenterManager.shared.reportWin(launch.kind)
        }
    }

    private func scheduleAI() {
        aiTask?.cancel()
        guard turn != 0, roundText == nil, !over else { return }
        let p = turn
        aiTask = Task {
            try? await Task.sleep(for: .milliseconds(850))
            guard !Task.isCancelled, turn == p, roundText == nil else { return }
            aiMove(p)
        }
    }

    private func aiMove(_ p: Int) {
        let options = CardRules.playable(game, hands[p], top: top, color: color)
        guard let card = chooseCard(p, options) else {
            if drawn || (pile.isEmpty && discard.count <= 1) { pass(p) } else {
                draw(p)
                if drawn { scheduleAI() }   // drew a playable card: play it on the next beat
            }
            return
        }
        var chosen: String?
        if CardRules.isWild(game, card) {
            let rest = hands[p].filter { $0 != card && !CardRules.isWild(game, $0) }
            let counts = CardRules.colorChoices(game).map { k in (k, rest.filter { CardRules.color(game, $0) == k }.count) }
            chosen = launch.difficulty == .easy ? CardRules.colorChoices(game).randomElement() : counts.max { $0.1 < $1.1 }?.0
        }
        play(p, card, color: chosen)
    }

    private func chooseCard(_ p: Int, _ options: [String]) -> String? {
        guard !options.isEmpty else { return nil }
        switch launch.difficulty {
        case .easy:
            return options.randomElement()
        case .medium:
            let plain = options.filter { !CardRules.isWild(game, $0) }
            return (plain.isEmpty ? options : plain).max { CardRules.points(game, $0) < CardRules.points(game, $1) }
        case .hard:
            let hand = hands[p]
            let nextCount = hands[nextIndex(p)].count
            func value(_ c: String) -> Int {
                var v = CardRules.points(game, c)
                if CardRules.isWild(game, c) { v -= hand.count > 2 ? 200 : 0 }   // keep wilds for the end
                let k = CardRules.color(game, c)
                v += hand.filter { CardRules.color(game, $0) == k }.count * 6   // stay on the color we hold most
                if game == .novaColor, ["S", "D", "W4", "R"].contains(CardRules.rank(game, c)) {
                    v += nextCount <= 3 ? 120 : -10
                }
                return v
            }
            return options.max { value($0) < value($1) }
        }
    }
}

// MARK: - Online board

struct CardRoomBoard: View {
    let game: CardGameType
    let st: JSONValue
    let priv: JSONValue
    let mySeat: Int?
    let busy: Bool
    let name: (Int) -> String
    let color: (Int) -> Color
    let send: (JSONValue) async -> Void

    @State private var selected: Int?
    @State private var pendingWild: String?
    @State private var showRules = false

    private var order: [Int] { st["order"].ints }
    private var turnSeat: Int? { st["turn"].int.flatMap { order.indices.contains($0) ? order[$0] : nil } }
    private var playing: Bool { st["phase"].string == "play" }
    private var myTurn: Bool { playing && turnSeat != nil && turnSeat == mySeat }
    private var handOK: Bool { priv["key"].string == "\(st["nonce"].string ?? ""):\(st["hand_no"].int ?? 0)" }
    private var hand: [String] { handOK ? priv["hand"].strings : [] }
    private var top: String { st["top"].string ?? "" }
    private var activeColor: String { st["color"].string ?? "" }
    private var pileCount: Int { st["pile_count"].int ?? 0 }
    private var drawn: Bool { st["drawn"].bool }
    private var playable: [String] { CardRules.playable(game, hand, top: top, color: activeColor) }
    private var canDraw: Bool { myTurn && handOK && !busy && !drawn && playable.isEmpty && pileCount > 0 }

    var body: some View {
        ZStack {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(order.filter { $0 != mySeat }, id: \.self) { s in
                        CardSeat(name: name(s), count: st["counts"][seat: s].int ?? 0, color: color(s),
                                 active: turnSeat == s && playing, score: st["scores"][seat: s].int ?? 0)
                    }
                }
                .padding(.top, 8)
                HStack {
                    Button { showRules = true } label: {
                        Label("Règles", systemImage: "questionmark.circle.fill").font(.caption.weight(.bold))
                    }
                    .foregroundStyle(Nova.cyan)
                    Spacer()
                    Text("Objectif \(st["target"].int ?? 100)").font(.caption.weight(.bold)).foregroundStyle(Nova.amber)
                }
                if playing {
                    if !top.isEmpty {
                        CardTableView(game: game, top: top, color: activeColor, pileCount: pileCount, dir: st["dir"].int ?? 1,
                                      canDraw: canDraw) {
                            Task { await send(["type": "draw"]) }
                        }
                    }
                    Text(lastText).font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary)
                        .lineLimit(2).multilineTextAlignment(.center).frame(minHeight: 18)
                    controls
                    HStack {
                        if let me = mySeat { ScorePill(label: "Vous", value: "\(st["scores"][seat: me].int ?? 0)", highlight: myTurn) }
                        Spacer()
                        Text(myTurn ? "À vous de jouer" : turnSeat.map { "Au tour de \(name($0))" } ?? "")
                            .font(.subheadline.weight(.bold)).foregroundStyle(myTurn ? Nova.amber : Nova.secondary)
                    }
                    if !handOK {
                        ProgressView().tint(Nova.cyan).frame(height: 110)
                    } else {
                        CardHandView(game: game, hand: hand, playable: Set(playable), active: myTurn && !busy && pendingWild == nil,
                                     selected: $selected) { tryPlay($0) }
                            .padding(.horizontal, -16)
                    }
                } else {
                    roundEnd
                }
            }
            if let pendingWild {
                CardColorPicker(game: game) { k in
                    self.pendingWild = nil
                    selected = nil
                    Task { await send(["type": "play", "card": .string(pendingWild), "color": .string(k)]) }
                } onCancel: { self.pendingWild = nil }
            }
        }
        .animation(.easeOut(duration: 0.2), value: pendingWild)
        .sheet(isPresented: $showRules) { CardRulesSheet(game: game) }
        .onChange(of: myTurn) { _, mine in
            selected = nil
            pendingWild = nil
            if mine { GameFeedback.tap() }
        }
        .onChange(of: hand.count) { _, _ in selected = nil }
    }

    private func tryPlay(_ c: String) {
        guard myTurn, !busy, playable.contains(c) else { GameFeedback.error(); return }
        if CardRules.isWild(game, c) { pendingWild = c; return }
        selected = nil
        GameFeedback.soft()
        Task { await send(["type": "play", "card": .string(c)]) }
    }

    private var lastText: String {
        let last = st["last"]
        guard let s = last["seat"].int else { return "" }
        let who = s == mySeat ? "Vous" : name(s)
        switch last["type"].string {
        case "play":
            guard let c = last["card"].string else { return who }
            var t = "\(who) · \(CardStyle.label(game, c))"
            if CardRules.isWild(game, c), let k = last["color"].string { t += " → \(CardStyle.colorName(game, k))" }
            if let v = last["victim"].int { t += " · \(v == mySeat ? "vous piochez" : name(v) + " pioche") \(last["drew"].int ?? 0)" }
            if let sk = last["skipped"].int { t += " · \(sk == mySeat ? "vous passez" : name(sk) + " passe")" }
            if game == .novaColor, CardRules.rank(game, c) == "R" { t += " · sens inversé" }
            return t
        case "draw": return last["passed"].bool ? "\(who) · pioche et passe" : "\(who) · pioche"
        case "pass": return "\(who) · passe"
        default: return ""
        }
    }

    @ViewBuilder private var controls: some View {
        if myTurn && handOK {
            if let c = CardHandView.card(at: selected, game: game, hand: hand), playable.contains(c) {
                GradientButton(title: "Jouer · \(CardStyle.label(game, c))", loading: busy, enabled: !busy) { tryPlay(c) }
            } else if drawn {
                GradientButton(title: "Garder la carte et passer", loading: busy, enabled: !busy) {
                    Task { await send(["type": "pass"]) }
                }
            } else if playable.isEmpty {
                GradientButton(title: pileCount == 0 ? "Passer" : "Piocher", loading: busy, enabled: !busy) {
                    Task { await send(["type": pileCount == 0 ? "pass" : "draw"]) }
                }
            } else {
                Text("Touchez une carte surélevée, puis encore pour la jouer").font(.footnote).foregroundStyle(Nova.secondary).frame(height: 44)
            }
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private var roundEnd: some View {
        let res = st["round_result"]
        let winner = res["winner"].int
        let headline: String = if let w = winner {
            "\(w == mySeat ? "Vous marquez" : name(w) + " marque") \(res["points"].int ?? 0) points"
        } else { "Manche bloquée, égalité" }
        return VStack(spacing: 10) {
            Text("Fin de la manche").font(.title3.weight(.heavy)).foregroundStyle(Nova.amber)
            Text((res["blocked"].bool && winner != nil ? "Manche bloquée. " : "") + headline)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
            ForEach(order, id: \.self) { s in
                let cards = st["revealed"][seat: s].strings
                HStack(spacing: -10) {
                    Text(s == mySeat ? "Vous" : name(s)).font(.caption.weight(.bold)).foregroundStyle(color(s))
                        .frame(width: 64, alignment: .leading).lineLimit(1)
                    ForEach(Array(cards.prefix(9).enumerated()), id: \.offset) { _, c in PlayingCardView(game: game, card: c, width: 26) }
                    Spacer(minLength: 12)
                    Text("\(st["scores"][seat: s].int ?? 0)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                }
            }
            if let u = parseRoomDate(st["until"].string) {
                HStack { Text("Manche suivante").font(.caption).foregroundStyle(Nova.secondary); Countdown(until: u) }
            }
        }
        .padding(16).glass(20, glow: true)
    }
}
