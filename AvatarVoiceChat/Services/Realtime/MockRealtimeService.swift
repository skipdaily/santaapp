import Foundation

/// A mock realtime service for SwiftUI previews and unit tests.
/// Simulates conversation phases without any network or audio dependencies.
@MainActor
final class MockRealtimeService: ObservableObject {

    @Published var connectionState: RealtimeConnectionState = .connected
    @Published var conversationPhase: ConversationPhase = .idle
    @Published var messages: [ConversationMessage] = [
        ConversationMessage(role: .user, text: "Hello, how are you?", isComplete: true),
        ConversationMessage(role: .assistant, text: "I'm doing great! How can I help you today?", isComplete: true)
    ]
    @Published var audioLevel: Float = 0
    @Published var isMicrophoneMuted: Bool = false

    private var timer: Timer?

    /// Simulates a session lifecycle for demo/preview purposes.
    func startSession() {
        connectionState = .connecting
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            connectionState = .connected
            conversationPhase = .idle
        }
    }

    func endSession() {
        timer?.invalidate()
        connectionState = .disconnected
        conversationPhase = .idle
    }

    func setMicrophoneEnabled(_ enabled: Bool) {
        isMicrophoneMuted = !enabled
    }

    /// Starts a repeating cycle through conversation phases for UI testing.
    func startDemoCycle() {
        let phases: [ConversationPhase] = [.listening, .thinking, .speaking, .idle]
        var index = 0
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.conversationPhase = phases[index % phases.count]
                if self.conversationPhase == .speaking {
                    self.audioLevel = Float.random(in: 0.2...0.8)
                } else {
                    self.audioLevel = 0
                }
                index += 1
            }
        }
    }
}
