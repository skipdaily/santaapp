import SwiftUI

/// Top-level avatar container that delegates to the active renderer style.
///
/// Swap renderers by changing `AppSettings.avatarStyle`. The container
/// passes uniform inputs to whichever concrete view is active.
struct AvatarView: View {
    let phase: ConversationPhase
    let mouthOpenness: CGFloat
    let style: AppSettings.AvatarStyle

    var body: some View {
        switch style {
        case .cartoon:
            LocalCartoonAvatarView(phase: phase, mouthOpenness: mouthOpenness)
        case .minimal:
            MinimalWaveformAvatarView(phase: phase, mouthOpenness: mouthOpenness)
        // TODO: Add future renderers here
        // case .local3D:
        //     Local3DAvatarView(phase: phase, mouthOpenness: mouthOpenness)
        // case .photoreal:
        //     RemotePhotorealAvatarView(phase: phase, mouthOpenness: mouthOpenness)
        }
    }
}

// MARK: - Minimal Waveform Avatar (alternative simple style)

/// A simple pulsing ring / waveform avatar for users who prefer a
/// non-character visual. Good for debugging audio flow.
struct MinimalWaveformAvatarView: View {
    let phase: ConversationPhase
    let mouthOpenness: CGFloat

    @State private var pulse = false

    private var ringColor: Color {
        switch phase {
        case .idle:      return .gray.opacity(0.4)
        case .listening: return .green
        case .thinking:  return .orange
        case .speaking:  return .blue
        }
    }

    var body: some View {
        ZStack {
            // Outer pulse ring
            Circle()
                .stroke(ringColor.opacity(0.25), lineWidth: 3)
                .frame(width: 220, height: 220)
                .scaleEffect(pulse ? 1.15 : 1.0)

            // Middle ring
            Circle()
                .stroke(ringColor.opacity(0.5), lineWidth: 4)
                .frame(width: 180, height: 180)
                .scaleEffect(1.0 + mouthOpenness * 0.12)

            // Inner filled circle
            Circle()
                .fill(
                    RadialGradient(
                        colors: [ringColor.opacity(0.6), ringColor.opacity(0.2)],
                        center: .center,
                        startRadius: 20,
                        endRadius: 80
                    )
                )
                .frame(width: 140, height: 140)
                .scaleEffect(1.0 + mouthOpenness * 0.08)

            // Phase icon
            phaseIcon
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(.white)
        }
        .animation(.easeInOut(duration: 0.15), value: mouthOpenness)
        .onAppear { pulse = true }
        .animation(
            .easeInOut(duration: 1.5).repeatForever(autoreverses: true),
            value: pulse
        )
    }

    @ViewBuilder
    private var phaseIcon: some View {
        switch phase {
        case .idle:      Image(systemName: "waveform")
        case .listening: Image(systemName: "mic.fill")
        case .thinking:  Image(systemName: "ellipsis")
        case .speaking:  Image(systemName: "waveform")
        }
    }
}

// MARK: - Preview

struct AvatarView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            AvatarView(phase: .speaking, mouthOpenness: 0.5, style: .cartoon)
                .previewDisplayName("Cartoon – Speaking")
            AvatarView(phase: .speaking, mouthOpenness: 0.5, style: .minimal)
                .previewDisplayName("Minimal – Speaking")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
