import SwiftUI

/// A polished 2D cartoon avatar rendered entirely in SwiftUI.
///
/// Features:
/// - Circular face with gradient and glow
/// - Animated eyes with periodic blinking
/// - Mouth animation driven by `mouthOpenness`
/// - Idle breathing motion
/// - Head bob while speaking
/// - Expression changes per conversation phase
/// - State-colored ring indicator
///
/// Structured so viseme-driven mouth shapes can be added later by extending
/// the mouth drawing code.
struct LocalCartoonAvatarView: View, AvatarRenderable {
    let phase: ConversationPhase
    let mouthOpenness: CGFloat

    // MARK: - Animation State

    @State private var blinkTrigger = false
    @State private var breathePhase = false
    @State private var headBob = false
    @State private var thinkingDots = 0

    // Blink timer
    @State private var blinkTimer: Timer?
    @State private var thinkingTimer: Timer?

    // MARK: - Colors

    private var stateGlowColor: Color {
        switch phase {
        case .idle:      return .indigo.opacity(0.15)
        case .listening: return .green.opacity(0.30)
        case .thinking:  return .orange.opacity(0.25)
        case .speaking:  return .blue.opacity(0.35)
        }
    }

    private var stateRingColor: Color {
        switch phase {
        case .idle:      return .gray.opacity(0.3)
        case .listening: return .green
        case .thinking:  return .orange
        case .speaking:  return .blue
        }
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            // Background glow
            backgroundGlow

            // Status ring
            statusRing

            // Face group with breathing + head bob
            faceGroup
                .scaleEffect(breathePhase ? 1.01 : 0.99)
                .offset(y: speakingBob)
        }
        .frame(width: 260, height: 300)
        .onAppear(perform: startAnimations)
        .onDisappear(perform: stopAnimations)
        .animation(.easeInOut(duration: 0.12), value: mouthOpenness)
        .animation(.easeInOut(duration: 0.3), value: phase)
    }

    // MARK: - Face Composition

    private var faceGroup: some View {
        ZStack {
            // Head / face shape
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.96, green: 0.90, blue: 0.82),
                            Color(red: 0.92, green: 0.84, blue: 0.74)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 180, height: 210)
                .shadow(color: .black.opacity(0.08), radius: 8, y: 4)

            // Cheek blush
            HStack(spacing: 100) {
                Circle()
                    .fill(Color.pink.opacity(0.12))
                    .frame(width: 35, height: 35)
                Circle()
                    .fill(Color.pink.opacity(0.12))
                    .frame(width: 35, height: 35)
            }
            .offset(y: 20)

            // Eyes
            eyesView
                .offset(y: -18)

            // Mouth
            mouthView
                .offset(y: 40)

            // Thinking indicator
            if phase == .thinking {
                thinkingIndicator
                    .offset(x: 70, y: -60)
            }
        }
    }

    // MARK: - Eyes

    private var eyesView: some View {
        HStack(spacing: 44) {
            singleEye
            singleEye
        }
    }

    private var singleEye: some View {
        ZStack {
            // Sclera (white)
            Ellipse()
                .fill(.white)
                .frame(width: eyeWidth, height: blinkTrigger ? 2 : eyeHeight)
                .shadow(color: .black.opacity(0.06), radius: 2, y: 1)

            if !blinkTrigger {
                // Iris
                Circle()
                    .fill(Color(red: 0.22, green: 0.25, blue: 0.35))
                    .frame(width: 16, height: 16)
                    .offset(y: pupilOffset)

                // Pupil
                Circle()
                    .fill(.black)
                    .frame(width: 9, height: 9)
                    .offset(y: pupilOffset)

                // Highlight
                Circle()
                    .fill(.white.opacity(0.9))
                    .frame(width: 4, height: 4)
                    .offset(x: 3, y: pupilOffset - 3)
            }
        }
        .animation(.easeInOut(duration: 0.08), value: blinkTrigger)
    }

    private var eyeWidth: CGFloat { 28 }

    private var eyeHeight: CGFloat {
        switch phase {
        case .listening: return 30   // slightly wider when listening
        case .thinking:  return 22   // slightly narrowed
        default:         return 26
        }
    }

    private var pupilOffset: CGFloat {
        switch phase {
        case .thinking: return -2  // looking slightly up
        case .listening: return 1  // looking slightly down (attentive)
        default: return 0
        }
    }

    // MARK: - Mouth

    private var mouthView: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let centerX = w / 2
            let centerY = h / 2

            // Openness from 0 (closed smile) to 1 (wide open)
            let openAmount = min(max(mouthOpenness, 0), 1)

            var path = Path()

            if openAmount < 0.05 {
                // Closed: gentle smile curve
                path.move(to: CGPoint(x: centerX - 18, y: centerY - 2))
                path.addQuadCurve(
                    to: CGPoint(x: centerX + 18, y: centerY - 2),
                    control: CGPoint(x: centerX, y: centerY + 8)
                )
                context.stroke(
                    path,
                    with: .color(Color(red: 0.75, green: 0.32, blue: 0.38)),
                    lineWidth: 2.5
                )
            } else {
                // Open: oval mouth shape
                let openHeight = 4 + openAmount * 22
                let openWidth  = 14 + openAmount * 10

                let mouthRect = CGRect(
                    x: centerX - openWidth,
                    y: centerY - openHeight / 2,
                    width: openWidth * 2,
                    height: openHeight
                )
                path.addEllipse(in: mouthRect)

                // Dark mouth interior
                context.fill(
                    path,
                    with: .color(Color(red: 0.30, green: 0.12, blue: 0.15))
                )

                // Lip outline
                context.stroke(
                    path,
                    with: .color(Color(red: 0.75, green: 0.32, blue: 0.38)),
                    lineWidth: 2.0
                )

                // Tongue hint when wide open
                if openAmount > 0.5 {
                    var tongue = Path()
                    tongue.addEllipse(in: CGRect(
                        x: centerX - 8,
                        y: centerY + openHeight * 0.1,
                        width: 16,
                        height: 10
                    ))
                    context.fill(
                        tongue,
                        with: .color(Color(red: 0.85, green: 0.45, blue: 0.45))
                    )
                }
            }
        }
        .frame(width: 80, height: 50)
    }

    // MARK: - Background Glow

    private var backgroundGlow: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [stateGlowColor, stateGlowColor.opacity(0)],
                    center: .center,
                    startRadius: 60,
                    endRadius: 160
                )
            )
            .frame(width: 320, height: 320)
            .blur(radius: 20)
    }

    // MARK: - Status Ring

    private var statusRing: some View {
        Circle()
            .stroke(stateRingColor, lineWidth: phase == .idle ? 1.5 : 2.5)
            .frame(width: 240, height: 240)
            .scaleEffect(phase == .listening ? 1.04 : 1.0)
            .opacity(phase == .idle ? 0.4 : 0.8)
            .animation(
                phase == .listening
                    ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true)
                    : .easeInOut(duration: 0.3),
                value: phase
            )
    }

    // MARK: - Thinking Indicator

    private var thinkingIndicator: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Color.orange)
                    .frame(width: 8, height: 8)
                    .opacity(thinkingDots > i ? 1.0 : 0.3)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: thinkingDots)
    }

    // MARK: - Computed Animation Values

    private var speakingBob: CGFloat {
        guard phase == .speaking else { return 0 }
        return headBob ? -3 : 3
    }

    // MARK: - Animation Lifecycle

    private func startAnimations() {
        // Breathing
        withAnimation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true)) {
            breathePhase = true
        }

        // Blinking at random intervals
        scheduleBlink()

        // Head bob while speaking
        withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
            headBob = true
        }

        // Thinking dots cycle
        thinkingTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            DispatchQueue.main.async {
                if phase == .thinking {
                    thinkingDots = (thinkingDots + 1) % 4
                } else {
                    thinkingDots = 0
                }
            }
        }
    }

    private func stopAnimations() {
        blinkTimer?.invalidate()
        blinkTimer = nil
        thinkingTimer?.invalidate()
        thinkingTimer = nil
    }

    private func scheduleBlink() {
        let interval = Double.random(in: 2.5...5.0)
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { _ in
            DispatchQueue.main.async {
                // Blink animation: close then open quickly
                withAnimation(.easeInOut(duration: 0.06)) {
                    blinkTrigger = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    withAnimation(.easeInOut(duration: 0.06)) {
                        blinkTrigger = false
                    }
                    scheduleBlink()
                }
            }
        }
    }
}

// MARK: - Preview

struct LocalCartoonAvatarView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LocalCartoonAvatarView(phase: .idle, mouthOpenness: 0)
                .previewDisplayName("Idle")
            LocalCartoonAvatarView(phase: .speaking, mouthOpenness: 0.6)
                .previewDisplayName("Speaking")
            LocalCartoonAvatarView(phase: .thinking, mouthOpenness: 0)
                .previewDisplayName("Thinking")
            LocalCartoonAvatarView(phase: .listening, mouthOpenness: 0)
                .previewDisplayName("Listening")
        }
        .padding()
        .background(Color(.systemBackground))
    }
}
