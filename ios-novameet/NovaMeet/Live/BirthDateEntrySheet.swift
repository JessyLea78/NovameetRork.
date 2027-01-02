import SwiftUI

/// Date de naissance : saisie unique quand elle manque (puis verrouillée côté serveur),
/// sinon demande de correction examinée par l'OWNER. Rien n'est modifié sans le serveur.
struct BirthDateEntrySheet: View {
    @State private var missingMode: Bool
    var onDone: () -> Void

    init(missing: Bool, onDone: @escaping () -> Void) {
        _missingMode = State(initialValue: missing)
        self.onDone = onDone
    }

    @State private var date = Calendar.current.date(byAdding: .year, value: -20, to: .now) ?? .now
    @State private var reason = ""
    @State private var confirm = false
    @State private var sending = false
    @State private var message: String?
    @State private var done = false

    private var iso: String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private var range: ClosedRange<Date> {
        let min = DateComponents(calendar: .current, year: 1900, month: 1, day: 1).date ?? .distantPast
        let max = Calendar.current.date(byAdding: .year, value: -13, to: .now) ?? .now
        return min...max
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date de naissance", selection: $date, in: range, displayedComponents: .date)
                        .foregroundStyle(.white)
                } footer: {
                    Text(missingMode
                         ? "Elle ne peut être saisie qu'une seule fois et ne sera jamais affichée publiquement. Une erreur se corrige ensuite uniquement sur demande examinée."
                         : "Votre date est verrouillée. Indiquez la bonne date et la raison : la demande est examinée avant toute modification.")
                }
                .listRowBackground(Nova.surface)

                if !missingMode {
                    Section("Raison de la correction") {
                        TextField("Ex. : erreur de saisie à l'inscription", text: $reason, axis: .vertical)
                            .lineLimit(2...4)
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(Nova.surface)
                }

                if let message {
                    Section { Text(message).font(.footnote).foregroundStyle(done ? Nova.cyan : Nova.amber) }
                        .listRowBackground(Nova.surface)
                }

                Section {
                    Button {
                        if missingMode { confirm = true } else { Task { await send() } }
                    } label: {
                        HStack {
                            Text(missingMode ? "Enregistrer ma date" : "Envoyer la demande").font(.headline)
                            Spacer()
                            if sending { ProgressView().tint(.white) }
                        }
                        .foregroundStyle(Nova.pink)
                    }
                    .disabled(sending || done || (!missingMode && reason.trimmingCharacters(in: .whitespaces).count < 5))
                }
                .listRowBackground(Nova.surface)
            }
            .scrollContentBackground(.hidden)
            .background(NovaBackground(intensity: 0.5))
            .navigationTitle(missingMode ? "Date de naissance" : "Demande de correction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(done ? "Fermer" : "Annuler") { onDone() }
                }
            }
            .confirmationDialog("Confirmer le \(date.formatted(date: .long, time: .omitted)) ?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button("Confirmer définitivement") { Task { await send() } }
            } message: {
                Text("Cette date ne pourra plus être modifiée sans demande de correction.")
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            if missingMode {
                try await API.setBirthDateOnce(iso)
                message = "Date enregistrée. Vous pouvez relancer votre LIVE."
            } else {
                try await API.requestBirthDateCorrection(iso, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))
                message = "Demande envoyée. Elle sera examinée avant toute modification."
            }
            done = true
            Haptics.success()
        } catch {
            let detail = String(describing: error).lowercased()
            if missingMode && detail.contains("birth_date_locked") {
                // Une date existe déjà : proposer immédiatement le parcours officiel
                // de correction au lieu de laisser l'utilisateur bloqué sur « Action non autorisée ».
                missingMode = false
                message = "Votre date est déjà enregistrée. Indiquez la bonne date et la raison de la correction."
            } else {
                message = friendlyLiveMessage(error)
            }
        }
    }
}
