import SwiftUI

struct QuizGameView: View {
    let launch: GameLaunch
    private var total: Int { max(1, questions.isEmpty ? launch.settings.quizCount : questions.count) }

    @State private var questions: [QuizQuestion] = []
    @State private var shuffled: [String] = []
    @State private var index = 0
    @State private var picked: String?
    @State private var remaining: Double = 15
    @State private var score = [0, 0]
    @State private var correct = [0, 0]
    @State private var quizQuestionsHistory: [JSONValue] = []
    @State private var quizAnswersHistory: [JSONValue] = []
    @State private var finished = false
    @State private var newBest = false
    @State private var timerTask: Task<Void, Never>?
    @State private var epoch = 0

    private var local2: Bool { launch.mode == .local2 }
    private var limit: Double { 15 }
    private var player: Int { local2 ? index % 2 : 0 }
    private var current: QuizQuestion? { questions.indices.contains(index) ? questions[index] : nil }

    var body: some View {
        GameScreen(title: "Quiz", kind: .quiz, onRestart: start) {
            ZStack {
                VStack(spacing: 18) {
                    hud
                    if let current {
                        questionCard(current)
                        VStack(spacing: 10) {
                            ForEach(shuffled, id: \.self) { a in answerButton(a, correctAnswer: current.answers[0]) }
                        }
                        .padding(.horizontal, 18)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)
                if finished {
                    if local2 {
                        GameOverCard(title: score[0] == score[1] ? "Égalité !" : "Joueur \(score[0] > score[1] ? 1 : 2) gagne !",
                                     subtitle: "\(score[0]) points contre \(score[1])", kind: .quiz, onReplay: start)
                    } else {
                        GameOverCard(title: "Quiz terminé", subtitle: "\(correct[0]) bonnes réponses sur \(total)",
                                     score: score[0], newBest: newBest, kind: .quiz, onReplay: start)
                    }
                }
            }
            .animation(.easeOut(duration: 0.25), value: finished)
        }
        .onAppear { if questions.isEmpty { start() } }
        .onDisappear { timerTask?.cancel(); epoch += 1 }
    }

    @ViewBuilder
    private var hud: some View {
        HStack(spacing: 10) {
            if local2 {
                ScorePill(label: "Joueur 1", value: "\(score[0])", highlight: player == 0)
                ScorePill(label: "Question", value: "\(min(index + 1, total))/\(total)")
                ScorePill(label: "Joueur 2", value: "\(score[1])", highlight: player == 1)
            } else {
                ScorePill(label: "Score", value: "\(score[0])", highlight: true)
                ScorePill(label: "Question", value: "\(min(index + 1, total))/\(total)")
                ScorePill(label: "Record", value: "\(ScoreStore.best(.quiz))")
            }
        }
    }

    private func questionCard(_ q: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(q.category.uppercased()).font(.caption.weight(.bold)).tracking(1).foregroundStyle(Nova.cyan)
                Spacer()
                if local2 { Text("Joueur \(player + 1)").font(.caption.weight(.bold)).foregroundStyle(Nova.pink) }
            }
            Text(q.q).font(.title3.weight(.bold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                CircularCountdown(fraction: remaining / limit,
                                  seconds: Int(ceil(max(0, remaining))),
                                  tint: Nova.violet, size: 52)
            }
            .onChange(of: remaining) { old, new in
                if Int(new) != Int(old), new < 3.5, picked == nil { GameFeedback.tick() }
            }
        }
        .padding(18)
        .glass(22, glow: true)
        .padding(.horizontal, 18)
        .id(index)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
    }

    private func answerButton(_ a: String, correctAnswer: String) -> some View {
        let revealed = picked != nil
        let isCorrect = a == correctAnswer
        let isPicked = a == picked
        return Button { answer(a) } label: {
            HStack {
                Text(a).font(.headline).foregroundStyle(.white).multilineTextAlignment(.leading)
                Spacer()
                if revealed && isCorrect { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.2, green: 0.95, blue: 0.6)) }
                if revealed && isPicked && !isCorrect { Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.pink) }
            }
            .padding(.horizontal, 18).frame(minHeight: 54)
        }
        .buttonStyle(Key3DStyle(radius: 16,
                                colors: revealed && isCorrect ? [Nova.mint.opacity(0.55), Nova.mint.opacity(0.22)]
                                    : revealed && isPicked ? [Nova.pink.opacity(0.5), Nova.pink.opacity(0.2)]
                                    : [Color(red: 0.16, green: 0.19, blue: 0.34), Color(red: 0.09, green: 0.11, blue: 0.22)],
                                depth: revealed && !isCorrect && !isPicked ? 2 : 5,
                                glow: revealed && isCorrect ? Nova.mint : revealed && isPicked ? Nova.pink : nil))
        .opacity(revealed && !isCorrect && !isPicked ? 0.5 : 1)
        .pop(on: revealed && isCorrect, amount: 1.05)
        .modifier(ShakeEffect(shakes: revealed && isPicked && !isCorrect ? 1 : 0))
        .animation(.easeInOut(duration: 0.4), value: revealed)
        .disabled(revealed)
    }

    private func start() {
        epoch += 1
        timerTask?.cancel()
        let s = launch.settings
        questions = QuizBank.pick(category: s.quizCategory, difficulty: s.quizDifficulty, count: s.quizCount)
        index = 0
        score = [0, 0]
        correct = [0, 0]
        quizQuestionsHistory = []
        quizAnswersHistory = []
        finished = false
        newBest = false
        load()
    }

    private func load() {
        picked = nil
        guard let current else { return }
        shuffled = current.answers.shuffled()
        remaining = limit
        timerTask?.cancel()
        timerTask = Task {
            while !Task.isCancelled && remaining > 0 {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled || picked != nil { return }
                remaining -= 0.1
            }
            if !Task.isCancelled && picked == nil { answer("") }
        }
    }

    private func answer(_ a: String) {
        guard picked == nil, let current else { return }
        timerTask?.cancel()
        picked = a
        let points = a == current.answers[0] ? 100 + Int((max(0, remaining) / limit) * 50) : 0
        if points > 0 {
            score[player] += points
            correct[player] += 1
            GameFeedback.success()
        } else {
            GameFeedback.error()
        }
        if !local2 {
            let snapshot = QuizHistorySnapshot.record(question: current, selected: a, remaining: remaining, points: points)
            quizQuestionsHistory.append(snapshot.question)
            quizAnswersHistory.append(snapshot.answers)
        }
        let e = epoch
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            guard e == epoch else { return }
            if index + 1 >= total {
                if !local2 {
                    let detail = QuizHistorySnapshot.detail(questions: quizQuestionsHistory, answers: quizAnswersHistory)
                    newBest = ScoreStore.record(.quiz, score: score[0], detail: detail)
                    GameCenterManager.shared.reportWin(.quiz)
                }
                finished = true
            } else {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { index += 1 }
                load()
            }
        }
    }
}
