import SwiftUI

/// Invitation letter shown only to the signed-in recipient returned by
/// `my_founder_invitations_v2()`. The server is authoritative for sender and status.
struct FounderLetter: View {
    let invitation: FounderInvitationMessage

    private var sender: String {
        invitation.sender_display_name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? invitation.sender_username.map { "@\($0)" }
            ?? "NovaMeet"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "crown.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Nova.founderGold)
                Spacer()
                Text("INVITATION FONDATEUR")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(2.2)
                    .foregroundStyle(Nova.founderGold.opacity(0.9))
            }
            Text("À l’attention de la personne invitée")
                .font(.caption)
                .foregroundStyle(Nova.founderGold.opacity(0.8))
            Text("Bienvenue dans l’histoire.")
                .font(.system(size: 23, weight: .bold, design: .serif))
                .foregroundStyle(Color(red: 0.20, green: 0.15, blue: 0.09))
            Text("\(sender) vous invite à rejoindre le cercle des fondateurs de NovaMeet. Votre place est personnelle et ne peut être activée que depuis le compte destinataire.")
                .font(.system(size: 15, design: .serif))
                .foregroundStyle(Color(red: 0.20, green: 0.15, blue: 0.09))
                .fixedSize(horizontal: false, vertical: true)
            if let note = invitation.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                Text("« \(note) »")
                    .font(.system(size: 15, weight: .medium, design: .serif).italic())
                    .foregroundStyle(Color(red: 0.20, green: 0.15, blue: 0.09))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider().overlay(Nova.founderGold.opacity(0.45))
            Text("Cette invitation expire le \(invitation.expires_at?.formatted(date: .abbreviated, time: .omitted) ?? "—"). Vous pourrez l’accepter ou la refuser depuis ce compte.")
                .font(.system(size: 12, design: .serif))
                .foregroundStyle(Color(red: 0.28, green: 0.22, blue: 0.16))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.95, blue: 0.86), Color(red: 0.91, green: 0.85, blue: 0.70)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.8), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
