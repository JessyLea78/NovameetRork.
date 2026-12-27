import SwiftUI

struct GameHistoryView: View {
    @Environment(AppSession.self) private var session
    @State private var entries: [GameHistoryEntry] = []
    @State private var profiles: [UUID: Profile] = [:]
    @State private var selectedGame = "all"
    @State private var loading = true
    @State private var error: String?

    private var games: [(String, String)] {
        [("all", "Tous les jeux")] + Array(Set(entries.map(\.game))).sorted().map { ($0, gameTitle($0)) }
    }
    private var filtered: [GameHistoryEntry] { selectedGame == "all" ? entries : entries.filter { $0.game == selectedGame } }
    private var currentUser: UUID { (try? API.me()) ?? session.userId ?? UUID() }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.55)
            Group {
                if loading {
                    ProgressView("Chargement de l'historique…").tint(Nova.cyan).foregroundStyle(.white)
                } else if let error {
                    ErrorBanner(message: error).padding(18)
                } else if entries.isEmpty {
                    ContentUnavailableView("Aucune partie terminée", systemImage: "clock.arrow.circlepath",
                                           description: Text("Vos parties terminées apparaîtront ici et seront synchronisées entre vos appareils."))
                        .foregroundStyle(.white)
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            Picker("Jeu", selection: $selectedGame) {
                                ForEach(games, id: \.0) { Text($0.1).tag($0.0) }
                            }
                            .pickerStyle(.menu)
                            .tint(.white).padding(.horizontal, 14).padding(.vertical, 8).glass(16)
                            ForEach(filtered) { entry in
                                NavigationLink {
                                    GameHistoryDetailView(entry: entry, profiles: profiles)
                                } label: {
                                    historyRow(entry)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                    .refreshable { await load() }
                }
            }
        }
        .navigationTitle("Historique des parties")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
    }

    private func historyRow(_ entry: GameHistoryEntry) -> some View {
        let mine = entry.results.first { $0.userId == currentUser }
        let others = entry.results.filter { $0.userId != currentUser }
        return HStack(spacing: 12) {
            Image(systemName: entry.game == "quiz" ? "questionmark.circle.fill" : "gamecontroller.fill")
                .font(.title2).foregroundStyle(Nova.cyan).frame(width: 44, height: 44).background(Nova.cyan.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(gameTitle(entry.game)).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                Text(others.isEmpty ? "Solo" : others.map { profiles[$0.userId]?.name ?? "Joueur" }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                Text(entry.finishedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(Nova.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(outcomeTitle(mine?.result ?? "draw"))
                    .font(.caption.weight(.bold)).foregroundStyle(outcomeColor(mine?.result ?? "draw"))
                Text("\(scoreText(mine?.score ?? 0)) pts")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(13).glass(18)
    }

    private func load() async {
        loading = true; error = nil
        do {
            let rows = try await API.gameHistory()
            entries = rows
            let ids = Array(Set(rows.flatMap(\.participants)))
            if !ids.isEmpty, let loaded = try? await API.profiles(ids: ids) {
                profiles = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
            }
        } catch { self.error = GameHistoryErrorMessage.display(for: error) }
        loading = false
    }
}

/// Distinguishes a known missing PostgREST schema-cache entry from ordinary RLS/network errors.
enum GameHistoryErrorMessage {
    static func display(for error: Error) -> String {
        let raw = String(describing: error).lowercased()
        guard raw.contains("pgrst205"), raw.contains("game_history") else { return friendlyMessage(error) }
        return "Le serveur n’expose pas encore l’historique des parties (game_history). Aucune ancienne partie n’a été supprimée. Réessayez après la mise à jour du schéma serveur."
    }
}

private struct GameHistoryDetailView: View {
    let entry: GameHistoryEntry
    let profiles: [UUID: Profile]
    private var quiz: JSONValue { entry.detail["quiz"] }
    private var questions: [JSONValue] { quiz["questions"].array }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.45)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    participants
                    if entry.game == "quiz" && !questions.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("QUESTIONS ET RÉPONSES").font(.caption.weight(.heavy)).tracking(1).foregroundStyle(Nova.secondary)
                            ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                                quizQuestion(index: index, question: question)
                            }
                        }
                    } else {
                        genericDetails
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(gameTitle(entry.game))
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.finishedAt.formatted(date: .complete, time: .shortened)).font(.subheadline).foregroundStyle(Nova.secondary)
            Label(entry.endReason == "abandon" ? "Partie terminée par abandon" : entry.endReason == "timeout" ? "Partie terminée par délai" : "Partie terminée",
                  systemImage: "checkered.flag").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            Text("Résultats").font(.headline).foregroundStyle(.white).padding(.top, 4)
            ForEach(entry.results) { result in
                HStack {
                    Text(profiles[result.userId]?.name ?? "Joueur")
                    Spacer()
                    Text(result.result == "score"
                         ? "Score : \(scoreText(result.score)) pts"
                         : "\(scoreText(result.score)) pts de jeu · +\(scoreText(result.points))")
                        .monospacedDigit()
                }
                .font(.subheadline).foregroundStyle(result.result == "win" ? Nova.cyan : .white.opacity(0.85))
            }
        }
        .padding(14).glass(20)
    }

    private var participants: some View {
        HStack(spacing: 10) {
            ForEach(entry.participants, id: \.self) { id in
                HStack(spacing: 6) {
                    Avatar(url: profiles[id]?.avatarURL, name: profiles[id]?.name ?? "?", size: 30)
                    Text(profiles[id]?.name ?? "Joueur").font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                }
                .padding(7).background(Color.white.opacity(0.06), in: Capsule())
            }
        }
    }

    private func quizQuestion(index: Int, question: JSONValue) -> some View {
        let correct = question["a"].array.first?.string ?? ""
        let category = question["c"].string ?? "mix"
        let difficulty = question["d"].int ?? 0
        let answers = quiz["answers"][String(index)]
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Question \(index + 1)").font(.caption.weight(.bold)).foregroundStyle(Nova.cyan)
                Spacer()
                Text("\(quizCategory(category)) · \(quizDifficulty(difficulty))")
                    .font(.caption2.weight(.semibold)).foregroundStyle(Nova.secondary)
            }
            Text(question["q"].string ?? "Question").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            Label("Bonne réponse : \(correct)", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.bold)).foregroundStyle(.green)
            ForEach(entry.results) { result in
                let rawPick = answers[String(result.seat)]["choice"].string ?? ""
                let picked = rawPick.isEmpty ? "(sans réponse)" : rawPick
                let isRight = !rawPick.isEmpty && rawPick == correct
                let remaining = answers[String(result.seat)]["remaining"].double ?? 0
                let calculated = isRight ? 100 + Int((remaining / 15.0 * 50.0).rounded(.down)) : 0
                let gain = Int(answers[String(result.seat)]["points"].double ?? Double(calculated))
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                    Text("\(profiles[result.userId]?.name ?? "Joueur") : \(picked) · +\(gain) pts")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption).foregroundStyle(isRight ? .green : Nova.pink)
            }
        }
        .padding(13).glass(18)
    }

    @ViewBuilder
    private var genericDetails: some View {
        let state = entry.detail["state"]
        let moves = state["moves"].array
        let rounds = state["history"].array
        if !moves.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("DÉROULÉ DES COUPS").font(.caption.weight(.heavy)).tracking(1).foregroundStyle(Nova.secondary)
                ForEach(Array(moves.enumerated()), id: \.offset) { i, move in
                    Text("\(i + 1). \(profiles[UUID(uuidString: move["player_id"].string ?? "") ?? UUID()]?.name ?? "Joueur") · case \(move["cell"].int ?? 0)")
                        .font(.caption).foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(14).glass(18)
        } else if !rounds.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("MANCHES").font(.caption.weight(.heavy)).tracking(1).foregroundStyle(Nova.secondary)
                ForEach(Array(rounds.enumerated()), id: \.offset) { _, round in
                    Text("Manche \(round["r"].int ?? 0) · \(round["h"].string ?? "?") / \(round["g"].string ?? "?") · \(round["w"].string ?? "draw")")
                        .font(.caption).foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(14).glass(18)
        } else {
            Text("La partie a été enregistrée. Les résultats sont conservés dans votre historique.")
                .font(.footnote).foregroundStyle(Nova.secondary).padding(14).glass(18)
        }
    }
}

private func gameTitle(_ game: String) -> String {
    switch game {
    case "tictactoe": "Morpion"
    case "connect4": "Puissance 4"
    case "rps": "Pierre-Feuille-Ciseaux"
    case "snakes_ladders": "Serpents et échelles"
    case "crazy_eights": "Huit américain"
    case "novacolor": "NovaColor"
    case "petitbac": "Petit bac"
    default: game.capitalized
    }
}

private func quizCategory(_ code: String) -> String {
    switch code {
    case "geo": "Géographie"
    case "science", "sciences": "Sciences et nature"
    case "history", "histoire": "Histoire"
    case "arts": "Arts"
    case "sport": "Sport"
    case "culture", "general": "Culture générale"
    case "cinema": "Cinéma et séries"
    case "musique": "Musique"
    case "jeux": "Jeux vidéo"
    case "animaux": "Animaux"
    default: code
    }
}

private func quizDifficulty(_ level: Int) -> String {
    switch level { case 1: "Facile"; case 2: "Moyen"; case 3: "Difficile"; default: "Mix" }
}

private func outcomeTitle(_ value: String) -> String {
    switch value { case "win": "Victoire"; case "loss": "Défaite"; case "score": "Score"; default: "Égalité" }
}

private func outcomeColor(_ value: String) -> Color {
    switch value { case "win": Nova.cyan; case "loss": Nova.pink; default: Nova.secondary }
}

private func scoreText(_ value: Double) -> String {
    value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
}
