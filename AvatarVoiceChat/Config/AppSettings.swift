import Foundation
import SwiftUI

/// Persistent app settings backed by UserDefaults via @AppStorage.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    // MARK: - Authentication

    @AppStorage("authMode") var authMode: AuthMode = .development
    @AppStorage("backendURL") var backendURL: String = ""

    // MARK: - Model / Voice

    @AppStorage("selectedModel") var selectedModel: String = "gpt-4o-realtime-preview-2024-12-17"
    @AppStorage("selectedVoice") var selectedVoice: String = "alloy"

    // MARK: - Conversation

    @AppStorage("systemPrompt") var systemPrompt: String = SessionConfig.defaultPrompt
    @AppStorage("conversationMode") var conversationMode: ConversationMode = .continuous

    // MARK: - Avatar

    @AppStorage("avatarStyle") var avatarStyle: AvatarStyle = .cartoon

    // MARK: - Debug

    @AppStorage("debugMode") var debugMode: Bool = false

    // MARK: - Enums (RawRepresentable<String> for @AppStorage)

    enum AuthMode: String, CaseIterable, Identifiable {
        case development
        case production

        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .development: return "Development (Direct API Key)"
            case .production: return "Production (Backend Token)"
            }
        }
    }

    enum ConversationMode: String, CaseIterable, Identifiable {
        case continuous
        case pushToTalk

        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .continuous: return "Continuous (Hands-free)"
            case .pushToTalk: return "Push-to-Talk"
            }
        }
    }

    enum AvatarStyle: String, CaseIterable, Identifiable {
        case cartoon
        case minimal

        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .cartoon: return "Cartoon Avatar"
            case .minimal: return "Minimal Waveform"
            }
        }
    }

    // MARK: - Available Options

    static let availableModels = [
        "gpt-4o-realtime-preview-2024-12-17",
        "gpt-4o-mini-realtime-preview-2024-12-17"
    ]

    static let availableVoices = [
        "alloy", "ash", "ballad", "coral", "echo", "sage", "shimmer", "verse"
    ]

    // MARK: - Helpers

    func buildSessionConfig() -> SessionConfig {
        SessionConfig(
            model: selectedModel,
            voice: selectedVoice,
            systemPrompt: systemPrompt,
            turnDetection: conversationMode == .continuous ? .serverVAD : .disabled,
            inputAudioTranscription: true,
            temperature: 0.8,
            maxResponseOutputTokens: 4096,
            vadThreshold: 0.62,
            silenceDurationMs: 1200,
            autoCreateResponse: false
        )
    }
}
