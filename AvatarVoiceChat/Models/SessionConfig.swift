import Foundation

/// Configuration for an OpenAI Realtime session.
struct SessionConfig {
    var model: String
    var voice: String
    var systemPrompt: String
    var turnDetection: TurnDetectionMode
    var inputAudioTranscription: Bool
    var temperature: Double
    var maxResponseOutputTokens: Int?
    var vadThreshold: Double
    var silenceDurationMs: Int
    var autoCreateResponse: Bool

    enum TurnDetectionMode: String, CaseIterable {
        case serverVAD = "server_vad"
        case disabled = "none"

        var displayName: String {
            switch self {
            case .serverVAD: return "Continuous (VAD)"
            case .disabled: return "Push-to-Talk"
            }
        }
    }

    static let defaultPrompt = """
    You are a warm, responsive, concise voice assistant inside an iPhone app. \
    Speak naturally, be helpful, keep responses fairly short for voice conversation, \
    and allow interruption gracefully. \
    IMPORTANT: After your initial greeting, do NOT speak again until the user speaks first. \
    Wait silently for the user. Only respond after the user has said something.
    """

    static let `default` = SessionConfig(
        model: "gpt-4o-realtime-preview-2024-12-17",
        voice: "alloy",
        systemPrompt: defaultPrompt,
        turnDetection: .serverVAD,
        inputAudioTranscription: true,
        temperature: 0.8,
        maxResponseOutputTokens: 4096,
        vadThreshold: 0.62,
        silenceDurationMs: 1200,
        autoCreateResponse: false
    )

    /// Converts this config into a session.update event payload for the data channel.
    func toSessionUpdatePayload() -> [String: Any] {
        var session: [String: Any] = [
            "modalities": ["text", "audio"],
            "instructions": systemPrompt,
            "voice": voice,
            "input_audio_format": "pcm16",
            "output_audio_format": "pcm16",
            "temperature": NSDecimalNumber(string: String(format: "%.1f", temperature))
        ]

        if inputAudioTranscription {
            session["input_audio_transcription"] = ["model": "whisper-1"]
        }

        if turnDetection == .serverVAD {
            session["turn_detection"] = [
                "type": "server_vad",
                "threshold": NSDecimalNumber(string: String(format: "%.2f", vadThreshold)),
                "prefix_padding_ms": 300,
                "silence_duration_ms": silenceDurationMs,
                "create_response": autoCreateResponse,
                "interrupt_response": true
            ] as [String: Any]
        } else {
            session["turn_detection"] = nil
        }

        if let maxTokens = maxResponseOutputTokens {
            session["max_response_output_tokens"] = maxTokens
        }

        return [
            "type": "session.update",
            "session": session
        ]
    }
}
