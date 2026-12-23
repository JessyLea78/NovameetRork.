import SwiftUI

/// Story context shown inline in a private conversation for both text and voice replies.
struct StoryReplyPreview: View {
    let storyId: UUID
    let senderName: String
    @State private var story: Story?

    var body: some View {
        HStack(spacing: 10) {
            if let story {
                MediaImage(ref: story.media, fit: true)
                    .frame(width: 46, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        if story.kind == "video" {
                            Image(systemName: "play.fill").font(.caption.bold()).foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.8), radius: 4)
                        }
                    }
            } else {
                Image(systemName: "camera.macro")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(Nova.cyan)
                    .frame(width: 46, height: 62)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Réponse de \(senderName)")
                    .font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
                Text(story?.author?.name ?? "Story NovaMeet")
                    .font(.caption2.weight(.medium)).foregroundStyle(.white).lineLimit(1)
                if let story, story.expiresAt <= Date() {
                    Text("Story expirée").font(.caption2).foregroundStyle(Nova.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: 250, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: storyId) { story = try? await API.story(storyId) }
    }
}
