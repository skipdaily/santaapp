import AVFoundation
import os

/// Manages AVAudioSession configuration for voice chat.
///
/// WebRTC handles actual audio capture and playback; this manager ensures
/// the system audio session is configured correctly and handles permissions.
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    private let logger = AppLogger.audio

    /// Configures the audio session for real-time voice chat.
    func configureForVoiceChat() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        logger.info("Audio session configured for voice chat")
    }

    /// Deactivates the audio session when conversation ends.
    func deactivate() {
        do {
            try AVAudioSession.sharedInstance().setActive(
                false, options: .notifyOthersOnDeactivation
            )
            logger.info("Audio session deactivated")
        } catch {
            logger.error("Failed to deactivate audio session: \(error.localizedDescription)")
        }
    }

    /// Checks and requests microphone permission. Returns `true` if granted.
    func requestMicrophonePermission() async -> Bool {
        let status = AVAudioSession.sharedInstance().recordPermission
        switch status {
        case .granted:
            return true
        case .denied:
            logger.warning("Microphone permission denied")
            return false
        case .undetermined:
            return await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            return false
        }
    }

    var microphonePermissionGranted: Bool {
        AVAudioSession.sharedInstance().recordPermission == .granted
    }
}
