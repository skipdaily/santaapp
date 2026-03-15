import Foundation

// MARK: - Connection State

/// Observable connection state for the realtime session.
enum RealtimeConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case error(String)

    var displayText: String {
        switch self {
        case .disconnected:  return "Disconnected"
        case .connecting:    return "Connecting…"
        case .connected:     return "Connected"
        case .reconnecting:  return "Reconnecting…"
        case .error(let msg): return "Error: \(msg)"
        }
    }

    var isActive: Bool {
        if case .connected = self { return true }
        return false
    }

    var statusColor: String {
        switch self {
        case .connected:    return "green"
        case .connecting, .reconnecting: return "yellow"
        case .error:        return "red"
        case .disconnected: return "gray"
        }
    }
}

// MARK: - Conversation Phase

/// High-level phase of the voice conversation for UI / avatar state.
enum ConversationPhase: String, Equatable {
    case idle
    case listening
    case thinking
    case speaking
}

// MARK: - Realtime Event Types

/// Known event types exchanged over the OpenAI Realtime data channel.
enum RealtimeEventType: String {
    // Client → Server
    case sessionUpdate                    = "session.update"
    case inputAudioBufferAppend           = "input_audio_buffer.append"
    case inputAudioBufferCommit           = "input_audio_buffer.commit"
    case responseCreate                   = "response.create"
    case responseCancel                   = "response.cancel"
    case conversationItemCreate           = "conversation.item.create"
    case conversationItemTruncate         = "conversation.item.truncate"

    // Server → Client
    case sessionCreated                   = "session.created"
    case sessionUpdated                   = "session.updated"
    case inputAudioBufferSpeechStarted    = "input_audio_buffer.speech_started"
    case inputAudioBufferSpeechStopped    = "input_audio_buffer.speech_stopped"
    case inputAudioBufferCommitted        = "input_audio_buffer.committed"
    case conversationItemCreated          = "conversation.item.created"
    case conversationItemInputAudioTranscriptionCompleted = "conversation.item.input_audio_transcription.completed"
    case responseCreated                  = "response.created"
    case responseOutputItemAdded          = "response.output_item.added"
    case responseContentPartAdded         = "response.content_part.added"
    case responseAudioTranscriptDelta     = "response.audio_transcript.delta"
    case responseAudioTranscriptDone      = "response.audio_transcript.done"
    case responseAudioDelta               = "response.audio.delta"
    case responseAudioDone                = "response.audio.done"
    case responseTextDelta                = "response.text.delta"
    case responseDone                     = "response.done"
    case error                            = "error"
    case rateLimitsUpdated                = "rate_limits.updated"
}

// MARK: - Parsed Server Event

/// A parsed server event from the data channel JSON payload.
struct RealtimeServerEvent {
    let type: RealtimeEventType
    let raw: [String: Any]

    var eventId: String?   { raw["event_id"] as? String }
    var responseId: String? {
        raw["response_id"] as? String
            ?? (raw["response"] as? [String: Any])?["id"] as? String
    }
    var itemId: String? {
        raw["item_id"] as? String
            ?? (raw["item"] as? [String: Any])?["id"] as? String
    }

    // Fields used by transcript and audio events
    var delta: String?      { raw["delta"] as? String }
    var transcript: String? { raw["transcript"] as? String }

    var errorMessage: String? {
        (raw["error"] as? [String: Any])?["message"] as? String
    }

    init?(json: [String: Any]) {
        guard let typeStr = json["type"] as? String,
              let type = RealtimeEventType(rawValue: typeStr) else {
            return nil
        }
        self.type = type
        self.raw  = json
    }
}

// MARK: - Service Errors

enum RealtimeError: LocalizedError {
    case microphonePermissionDenied
    case noBackendURLConfigured
    case sessionCreationFailed(String)

    var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied:
            return "Microphone access is required. Please enable it in Settings."
        case .noBackendURLConfigured:
            return "No backend URL configured. Set it in Settings or use Development mode."
        case .sessionCreationFailed(let msg):
            return "Session creation failed: \(msg)"
        }
    }
}
