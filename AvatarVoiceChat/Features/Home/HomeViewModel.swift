import SwiftUI
import Combine

/// View model for the Home screen. Bridges the realtime service state to
/// avatar animation inputs and exposes user-facing actions.
@MainActor
final class HomeViewModel: ObservableObject {

    // MARK: - Published (avatar inputs)

    @Published var avatarPhase: ConversationPhase = .idle
    @Published var mouthOpenness: CGFloat = 0
    @Published var connectionState: RealtimeConnectionState = .disconnected
    @Published var messages: [ConversationMessage] = []
    @Published var isMuted: Bool = false
    @Published var errorMessage: String?
    @Published var showError: Bool = false

    // MARK: - Dependencies

    let realtimeService: OpenAIRealtimeService
    private let settings: AppSettings

    private var cancellables = Set<AnyCancellable>()
    private var animationTimer: Timer?

    // MARK: - Init

    init(realtimeService: OpenAIRealtimeService, settings: AppSettings = .shared) {
        self.realtimeService = realtimeService
        self.settings = settings
        bindService()
        startAnimationLoop()
    }

    // MARK: - Bind Service → Published

    private func bindService() {
        realtimeService.$conversationPhase
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in
                self?.avatarPhase = phase
            }
            .store(in: &cancellables)

        realtimeService.$connectionState
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                self?.connectionState = state
            }
            .store(in: &cancellables)

        realtimeService.$messages
            .receive(on: RunLoop.main)
            .sink { [weak self] msgs in
                self?.messages = msgs
            }
            .store(in: &cancellables)

        realtimeService.$isMicrophoneMuted
            .receive(on: RunLoop.main)
            .sink { [weak self] muted in
                self?.isMuted = muted
            }
            .store(in: &cancellables)

        // Forward settings changes so SwiftUI refreshes views that
        // depend on settings-derived computed properties on this VM.
        settings.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    // MARK: - Animation Loop (~30 fps)

    private func startAnimationLoop() {
        animationTimer = Timer.scheduledTimer(
            withTimeInterval: 1.0 / 30.0,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.realtimeService.amplitudeAnalyzer.tick()
                self.mouthOpenness = self.realtimeService.amplitudeAnalyzer.mouthOpenness
            }
        }
    }

    // MARK: - Actions

    func startSession() {
        HapticsManager.shared.prepare()
        Task {
            do {
                try await realtimeService.startSession()
            } catch {
                errorMessage = error.localizedDescription
                showError = true
                HapticsManager.shared.error()
            }
        }
    }

    func endSession() {
        realtimeService.endSession()
        HapticsManager.shared.tap()
    }

    func toggleMicrophone() {
        let newEnabled = isMuted  // if currently muted, enable it
        realtimeService.setMicrophoneEnabled(newEnabled)
        HapticsManager.shared.tap()
    }

    func commitAudio() {
        realtimeService.commitAudioBuffer()
        HapticsManager.shared.tap()
    }

    func cancelResponse() {
        realtimeService.cancelResponse()
    }

    // MARK: - Computed

    var isSessionActive: Bool {
        connectionState.isActive
    }

    var isPushToTalk: Bool {
        settings.conversationMode == .pushToTalk
    }

    var lastAssistantMessage: String? {
        messages.last(where: { $0.role == .assistant })?.text
    }

    var lastUserMessage: String? {
        messages.last(where: { $0.role == .user })?.text
    }
}
