import SwiftUI

// MARK: - Shared pieces

/// Big neon letter of the round.
struct BacLetterBadge: View {
    let letter: String
    var size: CGFloat = 72
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Text(letter)
            .font(.system(size: size * 0.6, weight: .black, design: .rounded))
            .foregroundStyle(Nova.bg)
            .shadow(color: .white.opacity(0.6), radius: 0, y: 1.2)
            .frame(width: size, height: size)
            // A die: lit face, darker side showing its thickness.
            .bevelTile(radius: size * 0.26, colors: [Nova.mint.mix(with: .white, by: 0.2), Nova.cyan], depth: size * 0.09, glow: Nova.mint)
            .specularSheen(radius: size * 0.26, strength: 0.35)
            .keyframeAnimator(initialValue: 0.0, trigger: letter) { v, a in
                v.rotation3DEffect(.degrees(reduceMotion ? 0 : a), axis: (x: 1, y: 0.4, z: 0), perspective: 0.5)
            } keyframes: { _ in
                CubicKeyframe(-360, duration: 0.5)
                CubicKeyframe(-360, duration: 0.01)
                LinearKeyframe(0, duration: 0.001)
            }
            .pop(on: letter, amount: 1.2)
            .onChange(of: letter) { _, v in if !v.isEmpty { GameFeedback.roulette() } }
            .accessibilityLabel("Lettre \(letter)")
    }
}

/// One category: the full label on its own line(s), then a roomy text field.
struct BacField: View {
    let label: String
    @Binding var text: String
    let letter: String
    var disabled = false
    var focused = false

    var body: some View {
        let status = PetitBacRules.status("", letter: letter, answer: text)
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.caption.weight(.bold)).tracking(0.6)
                .foregroundStyle(focused ? Nova.mint : Nova.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                TextField("", text: $text, prompt: Text("\(letter)…").foregroundStyle(.white.opacity(0.25)))
                    .font(.body.weight(.semibold)).foregroundStyle(.white)
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .submitLabel(.next)
                    .disabled(disabled)
                    .onChange(of: text) { _, v in if v.count > 40 { text = String(v.prefix(40)) } }
                if status == .bad {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Nova.danger)
                        .accessibilityLabel("Ne commence pas par \(letter)")
                } else if !text.isEmpty {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Nova.mint.opacity(0.8))
                }
            }
            .frame(minHeight: 30)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glass(14, glow: focused)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Previous / Next / Done bar above the keyboard, shared by solo and online grids.
private struct BacKeyboardBar: ViewModifier {
    let cats: [String]
    var focus: FocusState<String?>.Binding

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                let i = focus.wrappedValue.flatMap { cats.firstIndex(of: $0) }
                Button { move(-1) } label: { Image(systemName: "chevron.up") }
                    .disabled(i == nil || i == 0)
                    .accessibilityLabel("Catégorie précédente")
                Button { move(1) } label: { Image(systemName: "chevron.down") }
                    .disabled(i == nil || i == cats.count - 1)
                    .accessibilityLabel("Catégorie suivante")
                Spacer()
                Button("Terminé") { focus.wrappedValue = nil }.fontWeight(.semibold)
            }
        }
    }

    private func move(_ d: Int) {
        guard let c = focus.wrappedValue, let i = cats.firstIndex(of: c), cats.indices.contains(i + d) else { return }
        GameFeedback.tap()
        focus.wrappedValue = cats[i + d]
    }
}

private func nextCategory(after c: String, in cats: [String]) -> String? {
    cats.firstIndex(of: c).flatMap { cats.indices.contains($0 + 1) ? cats[$0 + 1] : nil }
}

private func statusIcon(_ s: String, valid: Bool) -> some View {
    let (icon, color): (String, Color) = switch s {
    case "empty": ("minus.circle", Nova.secondary)
    case "bad": ("xmark.circle.fill", Nova.danger)
    case "doubt": (valid ? "questionmark.circle.fill" : "questionmark.circle", valid ? Nova.amber : Nova.secondary)
    default: (valid ? "checkmark.circle.fill" : "xmark.circle", valid ? Nova.mint : Nova.danger)
    }
    return Image(systemName: icon).foregroundStyle(color)
}

// MARK: - Solo against computer players

struct PetitBacGameView: View {
    let launch: GameLaunch

    enum Phase { case ready, write, review, results, over }

    @State private var phase: Phase = .ready
    @State private var round = 0
    @State private var letters: [String] = []
    @State private var answers: [String: String] = [:]
    @State private var robots: [[String: String]] = []
    @State private var honor: Set<String> = []
    @State private var points: [[String: Int]] = []
    @State private var scores: [Int] = []
    @State private var deadline = Date()
    @State private var timer: Task<Void, Never>?
    @FocusState private var focus: String?

    private var settings: GameSettings { launch.settings }
    private var cats: [String] { settings.pbCategories }
    private var robotCount: Int { max(1, min(3, launch.players - 1)) }
    private var letter: String { letters.indices.contains(round) ? letters[round] : "A" }
    private var names: [String] { ["Vous"] + ["Nova", "Pixel", "Orbit"].prefix(robotCount) }
    private var full: Bool { cats.allSatisfy { !(answers[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        GameScreen(title: "Petit Bac", kind: .petitBac, onRestart: start) {
            ZStack {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            header
                            switch phase {
                            case .ready: intro
                            case .write: writeGrid
                            case .review: review
                            case .results, .over: results
                            }
                        }
                        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: focus) { _, f in
                        guard let f else { return }
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(f, anchor: .center) }
                    }
                    .safeAreaInset(edge: .bottom) {
                        if phase == .write && focus == nil {
                            GradientButton(title: full ? "STOP !" : "Terminer la manche") { endWriting() }
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.ultraThinMaterial.opacity(0.6))
                        }
                    }
                }
                .modifier(BacKeyboardBar(cats: cats, focus: $focus))
                if phase == .over {
                    let best = scores.max() ?? 0
                    let won = scores.first == best && scores.filter { $0 == best }.count == 1
                    let tie = scores.first == best && !won
                    GameOverCard(title: won ? "Victoire !" : tie ? "Égalité" : "\(names[scores.firstIndex(of: best) ?? 1]) gagne",
                                 subtitle: zip(names, scores).map { "\($0) \($1)" }.joined(separator: " · "),
                                 score: scores.first, kind: .petitBac, onReplay: start)
                }
            }
            .animation(.easeOut(duration: 0.25), value: phase)
        }
        .onDisappear { timer?.cancel() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if phase == .write || phase == .review { BacLetterBadge(letter: letter, size: 52) }
            ScorePill(label: "Manche", value: "\(min(round + 1, settings.pbRounds))/\(settings.pbRounds)")
            ScorePill(label: "Score", value: "\(scores.first ?? 0)", highlight: phase == .results)
            Spacer(minLength: 0)
            if phase == .write { Countdown(until: deadline) }
        }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            Image(systemName: "list.bullet.rectangle.portrait.fill").font(.system(size: 54)).foregroundStyle(Nova.mint)
                .shadow(color: Nova.mint.opacity(0.6), radius: 14)
            Text("Trouvez un mot par catégorie commençant par la lettre tirée.")
                .font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
            Text("10 points pour une réponse unique, 5 si un adversaire a la même. Contre \(robotCount) robot\(robotCount > 1 ? "s" : "").")
                .font(.footnote).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
            GradientButton(title: "Tirer une lettre") { start() }.padding(.horizontal, 30)
        }
        .padding(20).glass(24)
        .padding(.top, 20)
    }

    private var writeGrid: some View {
        VStack(spacing: 10) {
            ForEach(cats, id: \.self) { c in
                BacField(label: PetitBacRules.label(c), text: binding(c), letter: letter, focused: focus == c)
                    .focused($focus, equals: c)
                    .onSubmit { focus = nextCategory(after: c, in: cats) }
                    .id(c)
            }
        }
    }

    private var review: some View {
        VStack(spacing: 10) {
            Text("Correction · lettre \(letter)").font(.headline).foregroundStyle(.white)
            Text("Les réponses absentes du dictionnaire sont refusées. Validez-les à l'honneur si elles sont justes.")
                .font(.caption).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
            ForEach(cats, id: \.self) { c in
                let text = answers[c] ?? ""
                let st = PetitBacRules.status(c, letter: letter, answer: text)
                VStack(alignment: .leading, spacing: 8) {
                    Text(PetitBacRules.label(c).uppercased()).font(.caption2.weight(.bold)).tracking(0.8).foregroundStyle(Nova.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        statusIcon(st.rawValue, valid: valid(st, c))
                        Text(text.isEmpty ? "—" : text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if st == .doubt {
                        Toggle("Valider à l'honneur", isOn: Binding(get: { honor.contains(c) }, set: { on in
                            if on { honor.insert(c) } else { honor.remove(c) }
                            GameFeedback.tap()
                        }))
                        .toggleStyle(.button).font(.caption.weight(.bold)).tint(Nova.amber)
                        .frame(minHeight: 44)
                    }
                    ForEach(Array(robots.enumerated()), id: \.offset) { i, r in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(names[i + 1]).font(.caption2.weight(.bold)).foregroundStyle(boardGamePlayerColors[(i + 1) % boardGamePlayerColors.count])
                            Text(r[c].flatMap { $0.isEmpty ? nil : $0 } ?? "—").font(.caption).foregroundStyle(.white.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).glass(16)
            }
            GradientButton(title: "Valider la correction") { score() }
        }
    }

    private var results: some View {
        VStack(spacing: 10) {
            Text("Résultats de la manche").font(.headline).foregroundStyle(.white)
            ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                let gained = points.indices.contains(i) ? points[i].values.reduce(0, +) : 0
                HStack {
                    Circle().fill(boardGamePlayerColors[i % boardGamePlayerColors.count]).frame(width: 10, height: 10)
                    Text(n).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("+\(gained)").font(.subheadline.weight(.bold)).foregroundStyle(Nova.mint)
                    Text("\(scores.indices.contains(i) ? scores[i] : 0)").font(.headline.monospacedDigit()).foregroundStyle(.white)
                        .frame(width: 50, alignment: .trailing)
                }
                .padding(12).glass(14)
            }
            if phase == .results {
                GradientButton(title: round + 1 >= settings.pbRounds ? "Voir le classement" : "Manche suivante") { next() }
            }
        }
    }

    private func binding(_ c: String) -> Binding<String> {
        Binding(get: { answers[c] ?? "" }, set: { answers[c] = $0 })
    }

    private func valid(_ st: PetitBacRules.Status, _ c: String) -> Bool {
        st == .ok || (st == .doubt && honor.contains(c))
    }

    private func start() {
        timer?.cancel()
        letters = Array(PetitBacRules.letters.shuffled().prefix(settings.pbRounds))
        scores = Array(repeating: 0, count: robotCount + 1)
        round = 0
        beginRound()
    }

    private func beginRound() {
        answers = [:]
        honor = []
        points = []
        robots = (0..<robotCount).map { _ in robotGrid() }
        deadline = Date().addingTimeInterval(Double(settings.pbDuration))
        phase = .write
        focus = cats.first
        timer?.cancel()
        let wait = Double(settings.pbDuration)
        timer = Task {
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled && phase == .write { endWriting() }
        }
    }

    /// Computer players answer from the word list; their success rate follows the difficulty.
    private func robotGrid() -> [String: String] {
        let rate = launch.difficulty == .easy ? 0.45 : launch.difficulty == .medium ? 0.65 : 0.85
        var g: [String: String] = [:]
        for c in cats where Double.random(in: 0..<1) < rate {
            g[c] = PetitBacRules.robotAnswer(c, letter: letter) ?? ""
        }
        return g
    }

    private func endWriting() {
        timer?.cancel()
        focus = nil
        GameFeedback.success()
        phase = .review
    }

    private func score() {
        let grids = [answers] + robots
        var pts: [[String: Int]] = grids.map { _ in [:] }
        for c in cats {
            var valids: [(Int, String)] = []
            for (i, g) in grids.enumerated() {
                let text = g[c] ?? ""
                let st = PetitBacRules.status(c, letter: letter, answer: text)
                let ok = i == 0 ? valid(st, c) : st == .ok
                if ok { valids.append((i, PetitBacRules.normalize(text))) } else { pts[i][c] = 0 }
            }
            for (i, n) in valids {
                pts[i][c] = valids.contains { $0.0 != i && $0.1 == n } ? 5 : 10
            }
        }
        points = pts
        for i in scores.indices { scores[i] += pts[i].values.reduce(0, +) }
        GameFeedback.soft()
        phase = .results
    }

    private func next() {
        if round + 1 >= settings.pbRounds {
            GameFeedback.success()
            let best = scores.max() ?? 0
            if scores.first == best, scores.filter({ $0 == best }).count == 1 {
                GameCenterManager.shared.reportWin(.petitBac)
            }
            phase = .over
        } else {
            round += 1
            beginRound()
        }
    }
}

// MARK: - Online board

struct PetitBacRoomBoard: View {
    let st: JSONValue
    let mySeat: Int?
    let busy: Bool
    let name: (Int) -> String
    let color: (Int) -> Color
    let send: (JSONValue) async -> Void

    @State private var answers: [String: String] = [:]
    @State private var sending = false
    @FocusState private var focus: String?

    private var cats: [String] { st["categories"].strings }
    private var labels: [String] { st["labels"].strings }
    private var letter: String { st["letter"].string ?? "" }
    private var phase: String { st["phase"].string ?? "write" }
    private var order: [Int] { st["order"].ints }
    private var submitted: Bool { mySeat.map { st["submitted"].ints.contains($0) } ?? true }
    private var roundKey: String { "\(st["nonce"].string ?? ""):\(st["round_index"].int ?? 0)" }
    private var full: Bool { cats.allSatisfy { !(answers[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }

    private func label(_ c: String) -> String {
        cats.firstIndex(of: c).flatMap { labels.indices.contains($0) ? labels[$0] : nil } ?? PetitBacRules.label(c)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    switch phase {
                    case "review": review
                    case "results": results
                    default: write
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: focus) { _, f in
                guard let f else { return }
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(f, anchor: .center) }
            }
            .safeAreaInset(edge: .bottom) {
                if phase == "write" && focus == nil { writeActions.padding(.horizontal, 14).padding(.vertical, 6) }
            }
        }
        .modifier(BacKeyboardBar(cats: cats, focus: $focus))
        .task(id: roundKey) { answers = [:] }
        .task(id: "\(roundKey)|\(st["deadline"].string ?? "")|\(phase)") { await autoSubmit() }
    }

    // Write

    private var write: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                BacLetterBadge(letter: letter, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    if let s = st["stopped_by"].int {
                        Text("\(s == mySeat ? "Vous avez" : name(s) + " a") crié STOP !")
                            .font(.caption.weight(.bold)).foregroundStyle(Nova.pink)
                    } else {
                        Text("\(st["submitted"].ints.count)/\(order.count) grilles envoyées")
                            .font(.caption).foregroundStyle(Nova.secondary)
                    }
                    if !submitted {
                        Text("STOP quand la grille est pleine : les autres ont 10 s.")
                            .font(.caption2).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if let d = parseRoomDate(st["deadline"].string) { Countdown(until: d) }
            }
            ForEach(cats, id: \.self) { c in
                BacField(label: label(c), text: Binding(get: { answers[c] ?? "" }, set: { answers[c] = $0 }), letter: letter,
                         disabled: submitted, focused: focus == c)
                    .focused($focus, equals: c)
                    .onSubmit { focus = nextCategory(after: c, in: cats) }
                    .id(c)
            }
        }
    }

    @ViewBuilder
    private var writeActions: some View {
        if submitted {
            Label("Grille envoyée, en attente des autres", systemImage: "checkmark.seal.fill")
                .font(.footnote.weight(.semibold)).foregroundStyle(Nova.mint)
                .frame(maxWidth: .infinity).frame(height: 44).glass(22)
        } else {
            HStack(spacing: 10) {
                Button { Task { await submit(stop: false) } } label: {
                    Text("Envoyer").font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50).glass(25)
                }
                .buttonStyle(PressableStyle())
                GradientButton(title: "STOP !", loading: sending, enabled: full && !busy) { Task { await submit(stop: true) } }
            }
            .disabled(sending || busy)
        }
    }

    private func submit(stop: Bool) async {
        guard !submitted, !sending else { return }
        sending = true
        focus = nil
        var obj: [String: JSONValue] = [:]
        for c in cats { obj[c] = .string((answers[c] ?? "").trimmingCharacters(in: .whitespaces)) }
        var move: [String: JSONValue] = ["type": "submit", "answers": .object(obj)]
        if stop { move["stop"] = true }
        await send(.object(move))
        sending = false
        GameFeedback.success()
    }

    /// Sends the grid just before time runs out so nothing typed is lost.
    private func autoSubmit() async {
        guard phase == "write", !submitted, let d = parseRoomDate(st["deadline"].string) else { return }
        let wait = d.timeIntervalSinceNow - 1.2
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        if Task.isCancelled { return }
        await submit(stop: false)
    }

    // Review

    private var review: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Correction · lettre \(letter)").font(.headline).foregroundStyle(.white)
                Spacer()
                if let u = parseRoomDate(st["until"].string) { Countdown(until: u) }
            }
            Text("Votez pour les réponses des autres. Hors dictionnaire : refusée sauf majorité de oui.")
                .font(.caption).foregroundStyle(Nova.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(cats, id: \.self) { c in
                VStack(alignment: .leading, spacing: 10) {
                    Text(label(c).uppercased()).font(.caption2.weight(.bold)).tracking(0.8).foregroundStyle(Nova.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(order, id: \.self) { seat in
                        reviewRow(seat: seat, cat: c)
                        if seat != order.last { Divider().overlay(Color.white.opacity(0.06)) }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).glass(16)
            }
            let ready = mySeat.map { st["ready"].ints.contains($0) } ?? true
            GradientButton(title: ready ? "Prêt · en attente (\(st["ready"].ints.count)/\(order.count))" : "J'ai fini de corriger",
                           enabled: !ready && !busy) {
                Task { await send(["type": "ready"]) }
            }
        }
    }

    private func reviewRow(seat: Int, cat: String) -> some View {
        let text = st["answers"][seat: seat][cat].string ?? ""
        let status = st["status"][seat: seat][cat].string ?? "empty"
        let votes = st["votes"]["\(seat):\(cat)"].object
        let yes = votes.values.filter(\.bool).count
        let no = votes.count - yes
        let valid = status == "ok" ? no <= yes : status == "doubt" ? yes > no : false
        let myVote = mySeat.flatMap { votes[String($0)] }
        let canVote = seat != mySeat && (status == "ok" || status == "doubt")
        return HStack(alignment: .center, spacing: 8) {
            statusIcon(status, valid: valid)
            VStack(alignment: .leading, spacing: 2) {
                Text(seat == mySeat ? "Vous" : name(seat)).font(.caption.weight(.bold)).foregroundStyle(color(seat))
                    .lineLimit(1)
                Text(text.isEmpty ? "—" : text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if canVote {
                voteButton(icon: "hand.thumbsup.fill", on: myVote.map(\.bool) == true, tint: Nova.mint) {
                    Task { await send(["type": "vote", "seat": .number(Double(seat)), "cat": .string(cat), "accept": true]) }
                }
                voteButton(icon: "hand.thumbsdown.fill", on: myVote.map { !$0.bool } == true, tint: Nova.danger) {
                    Task { await send(["type": "vote", "seat": .number(Double(seat)), "cat": .string(cat), "accept": false]) }
                }
            }
        }
    }

    private func voteButton(icon: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button { GameFeedback.tap(); action() } label: {
            Image(systemName: icon).font(.subheadline)
                .foregroundStyle(on ? Nova.bg : tint)
                .frame(width: 44, height: 44)
                .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(busy)
        .accessibilityLabel(icon.contains("up") ? "Accepter la réponse" : "Refuser la réponse")
    }

    // Results

    private var results: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Résultats · lettre \(letter)").font(.headline).foregroundStyle(.white)
                Spacer()
                if let u = parseRoomDate(st["until"].string) { Countdown(until: u) }
            }
            ForEach(order.sorted { (st["scores"][seat: $0].int ?? 0) > (st["scores"][seat: $1].int ?? 0) }, id: \.self) { seat in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle().fill(color(seat)).frame(width: 10, height: 10)
                        Text(seat == mySeat ? "Vous" : name(seat)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Spacer()
                        Text("+\(st["round_points"][seat: seat].int ?? 0)").font(.subheadline.weight(.bold)).foregroundStyle(Nova.mint)
                        Text("\(st["scores"][seat: seat].int ?? 0)").font(.headline.monospacedDigit()).foregroundStyle(.white)
                            .frame(width: 48, alignment: .trailing)
                    }
                    Text(cats.map { "\(label($0)) \(st["points"][seat: seat][$0].int ?? 0)" }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(Nova.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).glass(14)
            }
        }
    }
}
