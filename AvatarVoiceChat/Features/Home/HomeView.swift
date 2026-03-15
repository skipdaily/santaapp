import SwiftUI

/// Main conversation screen with the avatar, controls, and transcript.
struct HomeView: View {
    @StateObject private var viewModel: HomeViewModel
    @EnvironmentObject private var settings: AppSettings
    @State private var showSettings = false

    init(realtimeService: OpenAIRealtimeService) {
        _viewModel = StateObject(wrappedValue: HomeViewModel(realtimeService: realtimeService))
    }

    private var isPushToTalk: Bool {
        settings.conversationMode == .pushToTalk
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                backgroundGradient

                VStack(spacing: 0) {
                    // Connection status bar
                    connectionStatusBar
                        .padding(.top, 4)

                    Spacer(minLength: 12)

                    // Avatar
                    AvatarView(
                        phase: viewModel.avatarPhase,
                        mouthOpenness: viewModel.mouthOpenness,
                        style: settings.avatarStyle
                    )
                    .frame(height: 300)

                    // Phase label
                    phaseLabel
                        .padding(.top, 8)

                    Spacer(minLength: 12)

                    // Transcript
                    transcriptArea
                        .frame(maxHeight: 160)
                        .padding(.horizontal)

                    Spacer(minLength: 8)

                    // Controls
                    controlBar
                        .padding(.bottom, 16)

                    // Debug audio meter
                    if settings.debugMode {
                        debugAudioMeter
                            .padding(.bottom, 8)
                    }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(content: {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text("Avatar Voice Chat")
                        .font(.headline)
                        .foregroundColor(.primary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .imageScale(.large)
                    }
                }
            })
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .alert("Error", isPresented: $viewModel.showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "An unknown error occurred.")
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.12, green: 0.13, blue: 0.20),
                Color(red: 0.06, green: 0.07, blue: 0.14)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    // MARK: - Connection Status

    private var connectionStatusBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 8, height: 8)
            Text(viewModel.connectionState.displayText)
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.1))
        )
    }

    private var statusDotColor: Color {
        switch viewModel.connectionState {
        case .connected:               return .green
        case .connecting, .reconnecting: return .orange
        case .error:                   return .red
        case .disconnected:            return .gray
        }
    }

    // MARK: - Phase Label

    private var phaseLabel: some View {
        Text(phaseLabelText)
            .font(.subheadline)
            .foregroundColor(.white.opacity(0.6))
            .animation(.easeInOut, value: viewModel.avatarPhase)
    }

    private var phaseLabelText: String {
        switch viewModel.avatarPhase {
        case .idle:      return viewModel.isSessionActive ? "Ready" : "Tap Start to begin"
        case .listening: return "Listening…"
        case .thinking:  return "Thinking…"
        case .speaking:  return "Speaking…"
        }
    }

    // MARK: - Transcript

    private var transcriptArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(viewModel.messages) { message in
                        transcriptBubble(message)
                            .id(message.id)
                    }
                }
                .padding(.vertical, 8)
            }
            .onChange(of: viewModel.messages.count) { _ in
                if let lastId = viewModel.messages.last?.id {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.tertiarySystemBackground).opacity(0.6))
        )
    }

    private func transcriptBubble(_ message: ConversationMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 2) {
                Text(message.role == .user ? "You" : "AI")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))

                Text(message.text.isEmpty ? "…" : message.text)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(
                                message.role == .user
                                    ? Color.blue.opacity(0.15)
                                    : Color(.quaternarySystemFill)
                            )
                    )
            }

            if message.role == .assistant { Spacer(minLength: 40) }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Controls

    private var controlBar: some View {
        HStack(spacing: 24) {
            // Mute button
            controlButton(
                icon: viewModel.isMuted ? "mic.slash.fill" : "mic.fill",
                label: viewModel.isMuted ? "Unmute" : "Mute",
                color: viewModel.isMuted ? .red : .secondary,
                disabled: !viewModel.isSessionActive
            ) {
                viewModel.toggleMicrophone()
            }

            // Main action button
            if viewModel.isSessionActive {
                if isPushToTalk {
                    // Push-to-talk: hold to talk button
                    pushToTalkButton
                } else {
                    // End session button
                    controlButton(
                        icon: "stop.fill",
                        label: "End",
                        color: .red,
                        size: 64
                    ) {
                        viewModel.endSession()
                    }
                }
            } else {
                controlButton(
                    icon: "play.fill",
                    label: "Start",
                    color: .blue,
                    size: 64
                ) {
                    viewModel.startSession()
                }
            }

            // End / Cancel button
            if viewModel.isSessionActive && !isPushToTalk {
                controlButton(
                    icon: "xmark",
                    label: "Cancel",
                    color: .orange,
                    disabled: viewModel.avatarPhase != .speaking
                ) {
                    viewModel.cancelResponse()
                }
            } else if viewModel.isSessionActive && isPushToTalk {
                controlButton(
                    icon: "stop.fill",
                    label: "End",
                    color: .red
                ) {
                    viewModel.endSession()
                }
            } else {
                // Placeholder for layout symmetry
                controlButton(
                    icon: "info.circle",
                    label: "Info",
                    color: .secondary
                ) {
                    showSettings = true
                }
            }
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Push-to-Talk Button

    private var pushToTalkButton: some View {
        Button {
            viewModel.commitAudio()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "mic.badge.plus")
                    .font(.system(size: 28))
                    .frame(width: 64, height: 64)
                    .background(
                        Circle().fill(Color.green.opacity(0.15))
                    )
                Text("Send")
                    .font(.caption2)
            }
        }
        .foregroundColor(.green)
    }

    // MARK: - Reusable Control Button

    private func controlButton(
        icon: String,
        label: String,
        color: Color,
        size: CGFloat = 52,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: size == 64 ? 26 : 20))
                    .frame(width: size, height: size)
                    .background(
                        Circle()
                            .fill(color.opacity(disabled ? 0.05 : 0.12))
                    )
                Text(label)
                    .font(.caption2)
            }
        }
        .foregroundColor(disabled ? Color.gray.opacity(0.3) : color)
        .disabled(disabled)
    }

    // MARK: - Debug Audio Meter

    private var debugAudioMeter: some View {
        VStack(spacing: 2) {
            Text("Audio Level: \(String(format: "%.3f", viewModel.realtimeService.audioLevel))")
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.white.opacity(0.5))

            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.green)
                    .frame(
                        width: geo.size.width * CGFloat(viewModel.realtimeService.audioLevel),
                        height: 4
                    )
            }
            .frame(height: 4)
            .background(Color.gray.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 2))
        }
        .padding(.horizontal, 32)
    }
}

// MARK: - Preview

struct HomeView_Previews: PreviewProvider {
    static var previews: some View {
        HomeView(realtimeService: OpenAIRealtimeService())
            .environmentObject(AppSettings.shared)
    }
}
