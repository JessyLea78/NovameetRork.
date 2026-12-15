import SwiftUI

private struct Cell: Hashable { var x: Int; var y: Int }

struct SnakeGameView: View {
    let difficulty: GameDifficulty
    /// Online race: reports (score, finished) to the room; one life, no local end screen.
    var onReport: ((Int, Bool) -> Void)? = nil
    private let n = 16
    @State private var lastReport = Date.distantPast

    @State private var snake: [Cell] = []
    @State private var dir: SwipeDir = .right
    @State private var queued: [SwipeDir] = []
    @State private var food = Cell(x: 11, y: 8)
    @State private var score = 0
    @State private var running = false
    @State private var over = false
    @State private var newBest = false
    @State private var loop: Task<Void, Never>?
    @State private var eaten = 0

    private var multiplier: Int { difficulty == .easy ? 1 : difficulty == .medium ? 2 : 3 }
    private var baseInterval: Double { difficulty == .easy ? 0.17 : difficulty == .medium ? 0.12 : 0.085 }

    var body: some View {
        if onReport != nil { onlineContent } else { localContent }
    }

    private var onlineContent: some View {
        VStack(spacing: 10) {
            board
                .padding(.horizontal, 14)
                .gesture(DragGesture(minimumDistance: 12).onEnded { v in if let d = v.swipe { turn(d) } })
                .opacity(over ? 0.5 : 1)
            if over {
                Text("Serpent KO : score envoyé \(score)").font(.footnote.weight(.semibold)).foregroundStyle(Nova.cyan)
            } else if !running {
                GradientButton(title: snake.isEmpty ? "Commencer" : "Reprendre") { snake.isEmpty ? start() : resume() }
                    .padding(.horizontal, 40)
            } else {
                Text("Score \(score) · niveau \(level) · une seule vie").font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary)
                    .contentTransition(.numericText())
                dpad.scaleEffect(0.85)
            }
        }
        .onDisappear { pause() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in pause() }
    }

    private var localContent: some View {
        GameScreen(title: "Snake", kind: .snake, onRestart: start) {
            ZStack {
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        ScorePill(label: "Score", value: "\(score)", highlight: running)
                        ScorePill(label: "Record", value: "\(max(ScoreStore.best(.snake), score))")
                        ScorePill(label: "Niveau", value: "\(level)", highlight: level > 1)
                    }
                    board
                        .padding(.horizontal, 14)
                        .gesture(DragGesture(minimumDistance: 12).onEnded { v in if let d = v.swipe { turn(d) } })
                    if !running && !over {
                        GradientButton(title: snake.isEmpty ? "Commencer" : "Reprendre") { snake.isEmpty ? start() : resume() }
                            .padding(.horizontal, 40)
                    } else {
                        dpad
                        Text("Glissez ou utilisez la croix · ×\(multiplier) par gemme").font(.footnote).foregroundStyle(Nova.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
                if over {
                    GameOverCard(title: "Partie terminée", score: score, newBest: newBest, kind: .snake, onReplay: start)
                }
            }
            .animation(.easeOut(duration: 0.25), value: over)
        }
        .onDisappear { pause() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in pause() }
    }

    private var level: Int { 1 + eaten / 5 }
    private var interval: Double { max(baseInterval * 0.5, baseInterval * pow(0.92, Double(level - 1))) }

    private var board: some View {
        Snake3DBoard(size: n, snake: snake.map { (x: $0.x, y: $0.y) }, food: (x: food.x, y: food.y),
                     eaten: eaten, crashed: over, stepInterval: interval, paused: !running)
            .aspectRatio(0.92, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Nova.cyan.opacity(0.4), lineWidth: 1.2))
            .shadow(color: Nova.cyan.opacity(0.22), radius: 16)
            .contentShape(Rectangle())
            .accessibilityLabel("Arène Snake en 3D, score \(score), niveau \(level)")
    }

    private var dpad: some View {
        VStack(spacing: 6) {
            padButton(.up, "chevron.up")
            HStack(spacing: 56) {
                padButton(.left, "chevron.left")
                padButton(.right, "chevron.right")
            }
            padButton(.down, "chevron.down")
        }
        .disabled(!running)
        .opacity(running ? 1 : 0.4)
    }

    private func padButton(_ d: SwipeDir, _ icon: String) -> some View {
        Button { GameFeedback.tap(); turn(d) } label: {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Nova.cyan)
                .frame(width: 54, height: 44)
                .glass(14)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(d == .up ? "Haut" : d == .down ? "Bas" : d == .left ? "Gauche" : "Droite")
    }

    private func start() {
        loop?.cancel()
        snake = [Cell(x: 6, y: 8), Cell(x: 5, y: 8), Cell(x: 4, y: 8)]
        eaten = 0
        dir = .right
        queued = []
        score = 0
        over = false
        newBest = false
        placeFood()
        resume()
    }

    private func resume() {
        running = true
        loop?.cancel()
        loop = Task {
            while !Task.isCancelled && running {
                try? await Task.sleep(for: .seconds(interval))
                if Task.isCancelled { break }
                step()
            }
        }
    }

    private func pause() {
        running = false
        loop?.cancel()
    }

    private func turn(_ d: SwipeDir) {
        guard running else { return }
        let lastDir = queued.last ?? dir
        let opposite: Bool = switch (lastDir, d) {
        case (.up, .down), (.down, .up), (.left, .right), (.right, .left): true
        default: false
        }
        guard !opposite, d != lastDir, queued.count < 3 else { return }
        queued.append(d)
    }

    private func step() {
        if !queued.isEmpty { dir = queued.removeFirst() }
        guard let head = snake.first else { return }
        var next = head
        switch dir {
        case .up: next.y -= 1
        case .down: next.y += 1
        case .left: next.x -= 1
        case .right: next.x += 1
        }
        let eats = next == food
        let body = eats ? snake : Array(snake.dropLast())
        if next.x < 0 || next.y < 0 || next.x >= n || next.y >= n || body.contains(next) {
            gameOver()
            return
        }
        snake = [next] + body
        if eats {
            score = min(score + multiplier, 2000)
            let before = level
            eaten += 1
            if level > before { GameFeedback.success() } else { GameFeedback.eat() }
            placeFood()
            if let onReport, Date().timeIntervalSince(lastReport) > 3 {
                lastReport = Date()
                onReport(score, false)
            }
        }
    }

    private func placeFood() {
        let taken = Set(snake)
        var free: [Cell] = []
        for x in 0..<n { for y in 0..<n where !taken.contains(Cell(x: x, y: y)) { free.append(Cell(x: x, y: y)) } }
        if let f = free.randomElement() { food = f }
    }

    private func gameOver() {
        pause()
        GameFeedback.error()
        newBest = ScoreStore.record(.snake, score: score)
        over = true
        onReport?(score, true)
    }
}
