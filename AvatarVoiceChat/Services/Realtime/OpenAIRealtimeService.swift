import Foundation
import Combine
import os

/// Orchestrates the full realtime voice conversation lifecycle.
///
/// Responsibilities:
/// - Ephemeral key acquisition (dev / production modes)
/// - WebRTC connection setup and teardown
/// - Data-channel event parsing and dispatch
/// - Conversation state machine (idle → listening → thinking → speaking)
/// - Transcript management
/// - Reconnection with exponential back-off
@MainActor
final class OpenAIRealtimeService: ObservableObject {

    // MARK: - Published State

    @Published var connectionState: RealtimeConnectionState = .disconnected
    @Published var conversationPhase: ConversationPhase = .idle
    @Published var messages: [ConversationMessage] = []
    @Published var audioLevel: Float = 0
    @Published var isMicrophoneMuted: Bool = false

    // MARK: - Dependencies

    private let settings: AppSettings
    private let apiKeyManager: APIKeyManager
    private let audioSessionManager: AudioSessionManager
    let amplitudeAnalyzer: AmplitudeAnalyzer

    private let webRTCClient = WebRTCClient()
    private let logger = AppLogger.realtime

    // MARK: - Internal State

    private var currentResponseId: String?
    private var currentAssistantItemId: String?
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 3
    private let responseDelayAfterSpeechStopsNs: UInt64 = 700_000_000
    private var sessionConfig: SessionConfig?
    private var isSessionActive = false
    private var pendingResponseCreateTask: Task<Void, Never>?

    // MARK: - Init

    init(
        settings: AppSettings = .shared,
        apiKeyManager: APIKeyManager = .shared,
        audioSessionManager: AudioSessionManager = .shared,
        amplitudeAnalyzer: AmplitudeAnalyzer? = nil
    ) {
        self.settings = settings
        self.apiKeyManager = apiKeyManager
        self.audioSessionManager = audioSessionManager
        self.amplitudeAnalyzer = amplitudeAnalyzer ?? AmplitudeAnalyzer()

        configureWebRTCCallbacks()
    }

    // MARK: - Public API

    /// Starts a new realtime voice session.
    func startSession() async throws {
        guard connectionState != .connected, connectionState != .connecting else {
            logger.warning("Session already active or connecting")
            return
        }

        connectionState = .connecting
        messages = []
        reconnectAttempts = 0

        // 1 – Microphone permission
        let granted = await audioSessionManager.requestMicrophonePermission()
        guard granted else {
            connectionState = .error("Microphone denied")
            throw RealtimeError.microphonePermissionDenied
        }

        // 2 – Audio session
        do {
            try audioSessionManager.configureForVoiceChat()
        } catch {
            connectionState = .error("Audio config error")
            throw error
        }

        // 3 – Ephemeral key
        let ephemeralKey: String
        do {
            ephemeralKey = try await fetchEphemeralKey()
        } catch {
            connectionState = .error("Auth failed")
            throw error
        }

        // 4 – Session config
        let config = settings.buildSessionConfig()
        sessionConfig = config

        // 5 – WebRTC connect
        do {
            try await webRTCClient.connect(ephemeralKey: ephemeralKey, model: config.model)
            isSessionActive = true
            logger.info("Session started")
        } catch {
            connectionState = .error("Connection failed")
            throw error
        }
    }

    /// Tears down the current session.
    func endSession() {
        logger.info("Ending session")
        isSessionActive = false
        pendingResponseCreateTask?.cancel()
        pendingResponseCreateTask = nil
        webRTCClient.disconnect()
        audioSessionManager.deactivate()
        amplitudeAnalyzer.stop()
        connectionState = .disconnected
        conversationPhase = .idle
        currentResponseId = nil
        currentAssistantItemId = nil
    }

    /// Enables or disables the microphone.
    func setMicrophoneEnabled(_ enabled: Bool) {
        isMicrophoneMuted = !enabled
        webRTCClient.setMicrophoneEnabled(enabled)
    }

    /// Commits the current audio buffer (push-to-talk mode).
    func commitAudioBuffer() {
        webRTCClient.sendEvent(["type": RealtimeEventType.inputAudioBufferCommit.rawValue])
        webRTCClient.sendEvent(["type": RealtimeEventType.responseCreate.rawValue])
    }

    /// Interrupts the AI if it is currently speaking.
    func cancelResponse() {
        guard conversationPhase == .speaking else { return }
        webRTCClient.sendEvent(["type": RealtimeEventType.responseCancel.rawValue])
        amplitudeAnalyzer.setSpeaking(false)
        conversationPhase = .listening
    }

    // MARK: - WebRTC Callbacks Setup

    private func configureWebRTCCallbacks() {
        webRTCClient.onConnectionStateChanged = { [weak self] state in
            Task { @MainActor in self?.handleICEStateChange(state) }
        }
        webRTCClient.onDataChannelMessage = { [weak self] message in
            Task { @MainActor in self?.handleDataChannelMessage(message) }
        }
        webRTCClient.onDataChannelOpened = { [weak self] in
            Task { @MainActor in
                self?.logger.info("Data channel opened – waiting for session.created")
            }
        }
        webRTCClient.onAudioLevelUpdate = { [weak self] level in
            Task { @MainActor in
                self?.audioLevel = level
                self?.amplitudeAnalyzer.updateLevel(level)
            }
        }
    }

    // MARK: - ICE State

    private func handleICEStateChange(_ state: WebRTCConnectionState) {
        switch state {
        case .connected, .completed:
            logger.info("ICE connected")
            HapticsManager.shared.connected()

        case .disconnected:
            logger.warning("ICE disconnected")
            if isSessionActive { attemptReconnect() }

        case .failed:
            logger.error("ICE failed")
            if isSessionActive { attemptReconnect() }
            else { connectionState = .error("Connection failed") }

        case .closed:
            if isSessionActive { connectionState = .disconnected }

        default: break
        }
    }

    // MARK: - Ephemeral Key

    private func fetchEphemeralKey() async throws -> String {
        switch settings.authMode {
        case .development:
            let token = try await apiKeyManager.createEphemeralKey(
                model: settings.selectedModel,
                voice: settings.selectedVoice
            )
            return token.token

        case .production:
            guard let url = URL(string: settings.backendURL),
                  !settings.backendURL.isEmpty else {
                throw RealtimeError.noBackendURLConfigured
            }
            let token = try await apiKeyManager.fetchEphemeralKey(
                from: url,
                model: settings.selectedModel,
                voice: settings.selectedVoice
            )
            return token.token
        }
    }

    // MARK: - Data Channel Event Dispatch

    private func handleDataChannelMessage(_ raw: String) {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = RealtimeServerEvent(json: json) else {
            logger.warning("Unparsable data-channel message")
            return
        }

        if settings.debugMode {
            logger.debug("⇐ \(event.type.rawValue)")
        }

        switch event.type {
        case .sessionCreated:                        onSessionCreated(event)
        case .sessionUpdated:                        logger.info("Session config applied")
        case .inputAudioBufferSpeechStarted:         onSpeechStarted()
        case .inputAudioBufferSpeechStopped:         onSpeechStopped()
        case .conversationItemInputAudioTranscriptionCompleted:
                                                     onUserTranscription(event)
        case .responseCreated:                       onResponseCreated(event)
        case .responseOutputItemAdded:               onOutputItemAdded(event)
        case .responseAudioTranscriptDelta:          onTranscriptDelta(event)
        case .responseAudioTranscriptDone:           onTranscriptDone(event)
        case .responseAudioDone:                     onResponseAudioDone()
        case .responseDone:                          onResponseDone(event)
        case .error:                                 onError(event)
        default: break
        }
    }

    // MARK: - Event Handlers

    private func onSessionCreated(_ event: RealtimeServerEvent) {
        logger.info("Session created by server")
        connectionState = .connected
        conversationPhase = .idle
        reconnectAttempts = 0

        // Push our session config
        if let config = sessionConfig {
            webRTCClient.sendEvent(config.toSessionUpdatePayload())
        }

        // Send a one-time greeting, then wait for the user to speak
        sendGreeting()
    }

    private func sendGreeting() {
        let greetingEvent: [String: Any] = [
            "type": RealtimeEventType.responseCreate.rawValue,
            "response": [
                "modalities": ["text", "audio"],
                "instructions": "Say hi briefly and warmly in one short sentence, then wait for the user to speak. Do not ask a follow up question."
            ] as [String: Any]
        ]
        webRTCClient.sendEvent(greetingEvent)
    }

    private func onSpeechStarted() {
        pendingResponseCreateTask?.cancel()
        pendingResponseCreateTask = nil
        conversationPhase = .listening
        // If AI was speaking, it gets interrupted automatically by the server.
        if currentResponseId != nil {
            amplitudeAnalyzer.setSpeaking(false)
        }
        HapticsManager.shared.tap()
    }

    private func onSpeechStopped() {
        guard settings.conversationMode == .continuous else {
            conversationPhase = .thinking
            return
        }

        conversationPhase = .listening
        pendingResponseCreateTask?.cancel()
        pendingResponseCreateTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: self.responseDelayAfterSpeechStopsNs)
            guard !Task.isCancelled,
                  self.isSessionActive,
                  self.currentResponseId == nil,
                  self.settings.conversationMode == .continuous else { return }

            self.conversationPhase = .thinking
            self.webRTCClient.sendEvent(["type": RealtimeEventType.responseCreate.rawValue])
            self.pendingResponseCreateTask = nil
        }
    }

    private func onUserTranscription(_ event: RealtimeServerEvent) {
        guard let text = event.transcript, !text.isEmpty else { return }
        messages.append(ConversationMessage(role: .user, text: text, isComplete: true))
        trimMessages()
    }

    private func onResponseCreated(_ event: RealtimeServerEvent) {
        pendingResponseCreateTask?.cancel()
        pendingResponseCreateTask = nil
        currentResponseId = event.responseId
        conversationPhase = .thinking
    }

    private func onOutputItemAdded(_ event: RealtimeServerEvent) {
        if let itemId = event.itemId {
            currentAssistantItemId = itemId
            messages.append(ConversationMessage(id: itemId, role: .assistant, text: ""))
        }
        conversationPhase = .speaking
        amplitudeAnalyzer.setSpeaking(true)
    }

    private func onTranscriptDelta(_ event: RealtimeServerEvent) {
        guard let delta = event.delta,
              let id = currentAssistantItemId,
              let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[idx].text += delta
    }

    private func onTranscriptDone(_ event: RealtimeServerEvent) {
        guard let id = currentAssistantItemId,
              let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[idx].isComplete = true
    }

    private func onResponseAudioDone() {
        amplitudeAnalyzer.setSpeaking(false)
    }

    private func onResponseDone(_ event: RealtimeServerEvent) {
        pendingResponseCreateTask?.cancel()
        pendingResponseCreateTask = nil
        currentResponseId = nil
        currentAssistantItemId = nil
        if conversationPhase == .speaking {
            conversationPhase = .idle
            amplitudeAnalyzer.setSpeaking(false)
        }
        trimMessages()
    }

    private func onError(_ event: RealtimeServerEvent) {
        let msg = event.errorMessage ?? "Unknown server error"
        logger.error("Realtime error: \(msg)")
        if settings.debugMode {
            messages.append(ConversationMessage(role: .system, text: "⚠️ \(msg)", isComplete: true))
        }
    }

    // MARK: - Reconnection

    private func attemptReconnect() {
        guard reconnectAttempts < maxReconnectAttempts, isSessionActive else {
            connectionState = .error("Connection lost")
            endSession()
            return
        }
        self.reconnectAttempts += 1
        self.connectionState = .reconnecting
        logger.info("Reconnect attempt \(self.reconnectAttempts)/\(self.maxReconnectAttempts)")

        Task { [self] in
            let delay = UInt64(pow(2.0, Double(self.reconnectAttempts))) * 1_000_000_000
            try? await Task.sleep(nanoseconds: delay)
            guard self.isSessionActive else { return }
            webRTCClient.disconnect()
            do {
                try await startSession()
            } catch {
                logger.error("Reconnect failed: \(error.localizedDescription)")
                attemptReconnect()
            }
        }
    }

    // MARK: - Helpers

    private func trimMessages() {
        let max = 50
        if messages.count > max {
            messages = Array(messages.suffix(max))
        }
    }
}
