import XCTest
@testable import AvatarVoiceChat

// MARK: - ConversationMessage Tests

final class ConversationMessageTests: XCTestCase {

    func testMessageCreation() {
        let msg = ConversationMessage(role: .user, text: "Hello", isComplete: true)
        XCTAssertEqual(msg.role, .user)
        XCTAssertEqual(msg.text, "Hello")
        XCTAssertTrue(msg.isComplete)
        XCTAssertFalse(msg.id.isEmpty)
    }

    func testMessageEquality() {
        let id = "test-id"
        let a = ConversationMessage(id: id, role: .assistant, text: "Hi")
        let b = ConversationMessage(id: id, role: .assistant, text: "Hi")
        XCTAssertEqual(a, b)
    }

    func testMessageTextMutation() {
        var msg = ConversationMessage(role: .assistant, text: "")
        msg.text += "Hello"
        msg.text += " world"
        XCTAssertEqual(msg.text, "Hello world")
    }
}

// MARK: - SessionConfig Tests

final class SessionConfigTests: XCTestCase {

    func testDefaultConfig() {
        let config = SessionConfig.default
        XCTAssertEqual(config.voice, "alloy")
        XCTAssertEqual(config.turnDetection, .serverVAD)
        XCTAssertTrue(config.inputAudioTranscription)
        XCTAssertEqual(config.silenceDurationMs, 1200)
        XCTAssertFalse(config.autoCreateResponse)
    }

    func testSessionUpdatePayload() {
        let config = SessionConfig.default
        let payload = config.toSessionUpdatePayload()

        XCTAssertEqual(payload["type"] as? String, "session.update")

        let session = payload["session"] as? [String: Any]
        XCTAssertNotNil(session)
        XCTAssertEqual(session?["voice"] as? String, "alloy")

        let turnDetection = session?["turn_detection"] as? [String: Any]
        XCTAssertEqual(turnDetection?["silence_duration_ms"] as? Int, 1200)
        XCTAssertEqual(turnDetection?["create_response"] as? Bool, false)

        let modalities = session?["modalities"] as? [String]
        XCTAssertEqual(modalities, ["text", "audio"])
    }

    func testPushToTalkConfig() {
        var config = SessionConfig.default
        config.turnDetection = .disabled
        let payload = config.toSessionUpdatePayload()
        let session = payload["session"] as? [String: Any]

        // turn_detection should be nil for push-to-talk
        let td = session?["turn_detection"]
        XCTAssertTrue(td == nil || td is NSNull)
    }
}

// MARK: - RealtimeModels Tests

final class RealtimeModelsTests: XCTestCase {

    func testConnectionStateDisplay() {
        XCTAssertEqual(RealtimeConnectionState.connected.displayText, "Connected")
        XCTAssertTrue(RealtimeConnectionState.connected.isActive)
        XCTAssertFalse(RealtimeConnectionState.disconnected.isActive)
    }

    func testServerEventParsing() {
        let json: [String: Any] = [
            "type": "session.created",
            "event_id": "evt_123"
        ]
        let event = RealtimeServerEvent(json: json)
        XCTAssertNotNil(event)
        XCTAssertEqual(event?.type, .sessionCreated)
        XCTAssertEqual(event?.eventId, "evt_123")
    }

    func testServerEventParsingUnknownType() {
        let json: [String: Any] = ["type": "unknown.event.type"]
        let event = RealtimeServerEvent(json: json)
        XCTAssertNil(event)
    }

    func testServerEventTranscript() {
        let json: [String: Any] = [
            "type": "conversation.item.input_audio_transcription.completed",
            "transcript": "Hello world"
        ]
        let event = RealtimeServerEvent(json: json)
        XCTAssertEqual(event?.transcript, "Hello world")
    }

    func testServerEventDelta() {
        let json: [String: Any] = [
            "type": "response.audio_transcript.delta",
            "delta": "partial text"
        ]
        let event = RealtimeServerEvent(json: json)
        XCTAssertEqual(event?.delta, "partial text")
    }

    func testServerEventError() {
        let json: [String: Any] = [
            "type": "error",
            "error": ["message": "Rate limit exceeded"]
        ]
        let event = RealtimeServerEvent(json: json)
        XCTAssertEqual(event?.errorMessage, "Rate limit exceeded")
    }
}

// MARK: - AmplitudeAnalyzer Tests

@MainActor
final class AmplitudeAnalyzerTests: XCTestCase {

    func testInitialState() {
        let analyzer = AmplitudeAnalyzer()
        XCTAssertEqual(analyzer.amplitude, 0)
        XCTAssertEqual(analyzer.mouthOpenness, 0)
    }

    func testLevelUpdate() {
        let analyzer = AmplitudeAnalyzer()
        analyzer.updateLevel(0.5)
        // Tick several times to converge
        for _ in 0..<20 { analyzer.tick() }
        XCTAssertGreaterThan(analyzer.amplitude, 0.3)
        XCTAssertGreaterThan(analyzer.mouthOpenness, 0)
    }

    func testDecay() {
        let analyzer = AmplitudeAnalyzer()
        analyzer.updateLevel(0.8)
        for _ in 0..<10 { analyzer.tick() }
        let peakLevel = analyzer.amplitude

        // Stop feeding levels
        analyzer.updateLevel(0)
        for _ in 0..<30 { analyzer.tick() }
        XCTAssertLessThan(analyzer.amplitude, peakLevel)
    }

    func testStopResetsState() {
        let analyzer = AmplitudeAnalyzer()
        analyzer.updateLevel(0.7)
        for _ in 0..<10 { analyzer.tick() }
        analyzer.stop()
        XCTAssertEqual(analyzer.amplitude, 0)
        XCTAssertEqual(analyzer.mouthOpenness, 0)
    }
}

// MARK: - EphemeralToken Tests

final class EphemeralTokenTests: XCTestCase {

    func testTokenExpiry() {
        let expired = EphemeralToken(
            token: "ek_test",
            expiresAt: Date(timeIntervalSinceNow: -60)
        )
        XCTAssertTrue(expired.isExpired)

        let valid = EphemeralToken(
            token: "ek_test",
            expiresAt: Date(timeIntervalSinceNow: 3600)
        )
        XCTAssertFalse(valid.isExpired)
    }
}
