import Foundation
import WebRTC
import os

// MARK: - Connection State (framework-agnostic)

/// Abstraction over RTCIceConnectionState so callers don't need to import WebRTC.
enum WebRTCConnectionState: String, Sendable {
    case new, checking, connected, completed
    case disconnected, failed, closed
}

// MARK: - Errors

enum WebRTCError: LocalizedError {
    case failedToCreatePeerConnection
    case failedToCreateOffer
    case failedToConnect(statusCode: Int, message: String)
    case dataChannelUnavailable
    case notConnected

    var errorDescription: String? {
        switch self {
        case .failedToCreatePeerConnection:
            return "Failed to create WebRTC peer connection."
        case .failedToCreateOffer:
            return "Failed to create SDP offer."
        case .failedToConnect(let code, let msg):
            return "Connection to OpenAI failed (\(code)): \(msg)"
        case .dataChannelUnavailable:
            return "WebRTC data channel is not available."
        case .notConnected:
            return "WebRTC is not connected."
        }
    }
}

// MARK: - WebRTC Client

/// Low-level WebRTC client that manages the peer connection to OpenAI Realtime.
///
/// Audio flows through the media track; control events flow through the
/// `oai-events` data channel. All public callbacks are dispatched to the
/// main thread so callers don't need to worry about thread safety.
final class WebRTCClient: NSObject {

    // MARK: Callbacks (all dispatched to main thread)

    var onConnectionStateChanged: ((WebRTCConnectionState) -> Void)?
    var onDataChannelMessage: ((String) -> Void)?
    var onDataChannelOpened: (() -> Void)?
    var onRemoteAudioTrack: ((RTCAudioTrack) -> Void)?
    var onAudioLevelUpdate: ((Float) -> Void)?

    // MARK: Properties

    var isConnected: Bool {
        guard let pc = peerConnection else { return false }
        return pc.iceConnectionState == .connected || pc.iceConnectionState == .completed
    }

    var isMicrophoneEnabled: Bool {
        localAudioTrack?.isEnabled ?? false
    }

    // MARK: Private

    private let logger = AppLogger.webrtc

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )
    }()

    private var peerConnection: RTCPeerConnection?
    private var dataChannel: RTCDataChannel?
    private var localAudioTrack: RTCAudioTrack?
    private var remoteAudioTrack: RTCAudioTrack?
    private var statsTimer: Timer?

    // MARK: - Connect

    /// Establishes a WebRTC session with OpenAI Realtime.
    ///
    /// 1. Creates a peer connection with an audio transceiver
    /// 2. Opens an `oai-events` data channel for bidirectional JSON events
    /// 3. Generates an SDP offer and POSTs it to OpenAI
    /// 4. Sets the SDP answer from OpenAI, completing the handshake
    /// 5. Starts polling audio stats for avatar animation levels
    func connect(ephemeralKey: String, model: String) async throws {
        logger.info("Starting WebRTC connection – model: \(model)")

        // 1 ─ Peer connection config
        let config = RTCConfiguration()
        config.iceServers = [
            RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])
        ]
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually

        let constraints = RTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: ["DtlsSrtpKeyAgreement": "true"]
        )

        guard let pc = Self.factory.peerConnection(
            with: config,
            constraints: constraints,
            delegate: self
        ) else {
            throw WebRTCError.failedToCreatePeerConnection
        }
        peerConnection = pc

        // 2 ─ Local audio track (microphone)
        let audioConstraints = RTCMediaConstraints(
            mandatoryConstraints: nil, optionalConstraints: nil
        )
        let audioSource = Self.factory.audioSource(with: audioConstraints)
        let audioTrack = Self.factory.audioTrack(with: audioSource, trackId: "mic-audio")
        audioTrack.isEnabled = true
        pc.add(audioTrack, streamIds: ["local-stream"])
        localAudioTrack = audioTrack

        // 3 ─ Data channel
        let dcConfig = RTCDataChannelConfiguration()
        dcConfig.isOrdered = true
        guard let dc = pc.dataChannel(forLabel: "oai-events", configuration: dcConfig) else {
            throw WebRTCError.dataChannelUnavailable
        }
        dc.delegate = self
        dataChannel = dc

        // 4 ─ SDP offer
        let offerConstraints = RTCMediaConstraints(
            mandatoryConstraints: [
                kRTCMediaConstraintsOfferToReceiveAudio: kRTCMediaConstraintsValueTrue
            ],
            optionalConstraints: nil
        )

        let offer = try await createOffer(pc: pc, constraints: offerConstraints)
        try await setLocalDescription(pc: pc, sdp: offer)
        logger.info("SDP offer created, sending to OpenAI…")

        // 5 ─ Exchange SDP with OpenAI
        let answerSDP = try await exchangeSDP(
            offerSDP: offer.sdp,
            ephemeralKey: ephemeralKey,
            model: model
        )

        let answer = RTCSessionDescription(type: .answer, sdp: answerSDP)
        try await setRemoteDescription(pc: pc, sdp: answer)
        logger.info("WebRTC handshake complete")

        // 6 ─ Audio level polling for avatar animation
        startAudioLevelPolling()
    }

    // MARK: - Send Event

    /// Sends a JSON dictionary over the data channel.
    func sendEvent(_ event: [String: Any]) {
        guard let dc = dataChannel, dc.readyState == .open else {
            logger.warning("Data channel not open – dropping event")
            return
        }
        let sanitizedEvent = sanitizeJSONObject(event)
        guard let data = try? JSONSerialization.data(withJSONObject: sanitizedEvent),
              let json = String(data: data, encoding: .utf8) else {
            logger.error("Failed to serialize event to JSON")
            return
        }
        let buffer = RTCDataBuffer(data: Data(json.utf8), isBinary: false)
        dc.sendData(buffer)
    }

    private func sanitizeJSONObject(_ value: Any) -> Any {
        switch value {
        case let dictionary as [String: Any]:
            var sanitized: [String: Any] = [:]
            for (key, nestedValue) in dictionary {
                sanitized[key] = sanitizeJSONObject(nestedValue)
            }
            return sanitized

        case let array as [Any]:
            return array.map { sanitizeJSONObject($0) }

        case let double as Double:
            return roundedJSONNumber(double)

        case let float as Float:
            return roundedJSONNumber(Double(float))

        default:
            return value
        }
    }

    private func roundedJSONNumber(_ value: Double, scale: Double = 1_000_000) -> Double {
        (value * scale).rounded() / scale
    }

    // MARK: - Microphone Control

    func setMicrophoneEnabled(_ enabled: Bool) {
        localAudioTrack?.isEnabled = enabled
        logger.info("Microphone \(enabled ? "enabled" : "muted")")
    }

    // MARK: - Disconnect

    func disconnect() {
        logger.info("Disconnecting WebRTC…")
        stopAudioLevelPolling()
        dataChannel?.close()
        dataChannel = nil
        localAudioTrack = nil
        remoteAudioTrack = nil
        peerConnection?.close()
        peerConnection = nil
    }

    // MARK: - Private – SDP Helpers

    private func createOffer(
        pc: RTCPeerConnection,
        constraints: RTCMediaConstraints
    ) async throws -> RTCSessionDescription {
        try await withCheckedThrowingContinuation { continuation in
            pc.offer(for: constraints) { sdp, error in
                if let error { continuation.resume(throwing: error) }
                else if let sdp { continuation.resume(returning: sdp) }
                else { continuation.resume(throwing: WebRTCError.failedToCreateOffer) }
            }
        }
    }

    private func setLocalDescription(
        pc: RTCPeerConnection,
        sdp: RTCSessionDescription
    ) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(sdp) { error in
                if let error { c.resume(throwing: error) }
                else { c.resume() }
            }
        }
    }

    private func setRemoteDescription(
        pc: RTCPeerConnection,
        sdp: RTCSessionDescription
    ) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(sdp) { error in
                if let error { c.resume(throwing: error) }
                else { c.resume() }
            }
        }
    }

    private func exchangeSDP(
        offerSDP: String,
        ephemeralKey: String,
        model: String
    ) async throws -> String {
        guard let url = URL(string: "https://api.openai.com/v1/realtime?model=\(model)") else {
            throw WebRTCError.failedToConnect(statusCode: 0, message: "Invalid URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(ephemeralKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(offerSDP.utf8)
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw WebRTCError.failedToConnect(statusCode: 0, message: "Invalid HTTP response")
        }
        guard http.statusCode == 201 else {
            let body = String(data: data, encoding: .utf8) ?? "unknown"
            logger.error("SDP exchange failed (\(http.statusCode)): \(body)")
            throw WebRTCError.failedToConnect(statusCode: http.statusCode, message: body)
        }
        guard let answer = String(data: data, encoding: .utf8), !answer.isEmpty else {
            throw WebRTCError.failedToConnect(statusCode: 201, message: "Empty SDP answer")
        }
        logger.info("Received SDP answer from OpenAI")
        return answer
    }

    // MARK: - Private – Audio Level Polling

    private func startAudioLevelPolling() {
        statsTimer = Timer.scheduledTimer(
            withTimeInterval: 1.0 / 30.0,
            repeats: true
        ) { [weak self] _ in
            self?.pollAudioStats()
        }
    }

    private func stopAudioLevelPolling() {
        statsTimer?.invalidate()
        statsTimer = nil
    }

    /// Polls WebRTC statistics for inbound audio level.
    /// Falls back gracefully if the stats don't contain `audioLevel`.
    private func pollAudioStats() {
        guard let pc = peerConnection else { return }

        pc.statistics { [weak self] report in
            guard let self else { return }
            var maxLevel: Float = 0.0

            for (_, stats) in report.statistics {
                guard stats.type == "inbound-rtp" else { continue }
                guard (stats.values["kind"] as? String) == "audio"
                   || (stats.values["mediaType"] as? String) == "audio" else { continue }

                if let level = stats.values["audioLevel"] as? NSNumber {
                    maxLevel = max(maxLevel, level.floatValue)
                }
            }

            DispatchQueue.main.async {
                self.onAudioLevelUpdate?(maxLevel)
            }
        }
    }
}

// MARK: - RTCPeerConnectionDelegate

extension WebRTCClient: RTCPeerConnectionDelegate {

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange stateChanged: RTCSignalingState) {
        logger.debug("Signaling state → \(stateChanged.rawValue)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didAdd stream: RTCMediaStream) {
        logger.info("Remote stream added – \(stream.audioTracks.count) audio track(s)")
        if let track = stream.audioTracks.first {
            remoteAudioTrack = track
            DispatchQueue.main.async { [weak self] in
                self?.onRemoteAudioTrack?(track)
            }
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didRemove stream: RTCMediaStream) {
        logger.info("Remote stream removed")
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        logger.debug("Negotiation needed")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange newState: RTCIceConnectionState) {
        logger.info("ICE connection → \(newState.rawValue)")
        let mapped: WebRTCConnectionState
        switch newState {
        case .new:          mapped = .new
        case .checking:     mapped = .checking
        case .connected:    mapped = .connected
        case .completed:    mapped = .completed
        case .disconnected: mapped = .disconnected
        case .failed:       mapped = .failed
        case .closed:       mapped = .closed
        case .count:        return
        @unknown default:   return
        }
        DispatchQueue.main.async { [weak self] in
            self?.onConnectionStateChanged?(mapped)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didChange newState: RTCIceGatheringState) {
        logger.debug("ICE gathering → \(newState.rawValue)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didGenerate candidate: RTCIceCandidate) {
        // ICE candidates are gathered automatically (trickle ICE).
    }

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection,
                        didOpen dataChannel: RTCDataChannel) {
        logger.info("Remote-opened data channel: \(dataChannel.label)")
        if dataChannel.label == "oai-events" {
            self.dataChannel = dataChannel
            dataChannel.delegate = self
            DispatchQueue.main.async { [weak self] in
                self?.onDataChannelOpened?()
            }
        }
    }
}

// MARK: - RTCDataChannelDelegate

extension WebRTCClient: RTCDataChannelDelegate {

    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        logger.info("Data channel state → \(dataChannel.readyState.rawValue)")
        if dataChannel.readyState == .open {
            DispatchQueue.main.async { [weak self] in
                self?.onDataChannelOpened?()
            }
        }
    }

    func dataChannel(_ dataChannel: RTCDataChannel,
                     didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary,
              let message = String(data: buffer.data, encoding: .utf8) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onDataChannelMessage?(message)
        }
    }
}
