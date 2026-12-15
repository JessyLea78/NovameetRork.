import SwiftUI

/// Transient feedback (real success / real error) shown above content.
@Observable
final class ToastCenter {
    struct Item: Equatable, Identifiable {
        let id = UUID()
        let message: String
        let isError: Bool
    }
    var current: Item?
    /// The app-wide instance, for services outside the view tree (calls).
    @ObservationIgnored static weak var shared: ToastCenter?

    init() { ToastCenter.shared = self }

    func show(_ message: String, error: Bool = false) {
        let item = Item(message: message, isError: error)
        current = item
        if error { Haptics.error() } else { Haptics.success() }
        Task {
            try? await Task.sleep(for: .seconds(error ? 4 : 2.4))
            if current?.id == item.id { current = nil }
        }
    }

    func error(_ error: Error) { show(friendlyMessage(error), error: true) }
}

struct ToastOverlay: View {
    @Environment(ToastCenter.self) private var toast
    var body: some View {
        VStack {
            if let item = toast.current {
                HStack(spacing: 10) {
                    Image(systemName: item.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(item.isError ? Nova.danger : Nova.cyan)
                    Text(item.message).font(.subheadline.weight(.medium)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .glass(22, glow: !item.isError)
                .padding(.horizontal, 20)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { toast.current = nil }
            }
            Spacer()
        }
        .padding(.top, 8)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: toast.current)
    }
}
