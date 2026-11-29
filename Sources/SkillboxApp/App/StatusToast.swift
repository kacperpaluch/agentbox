import SwiftUI
import SkillboxCore

struct StatusToast: View {
    let text: String
    let onClose: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Label(text, systemImage: "info.circle.fill")
            Button(action: onClose) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Zamknij")
        }
        .font(.callout).padding(.horizontal, 16).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule()).shadow(radius: 8).padding(.bottom, 14)
    }
}
