import Foundation
import Combine

/// Analyzes audio amplitude and produces smoothed values for avatar animation.
///
/// Receives raw audio levels from the WebRTC stats poller or synthetic
/// generation, and outputs a normalized `mouthOpenness` for the avatar.
@MainActor
final class AmplitudeAnalyzer: ObservableObject {

    /// Smoothed amplitude (0.0 – 1.0).
    @Published private(set) var amplitude: CGFloat = 0

    /// Mouth openness mapped from amplitude with perceptual curve (0.0 – 1.0).
    @Published private(set) var mouthOpenness: CGFloat = 0

    // Tuning constants
    private let smoothingFactor: CGFloat = 0.35
    private let decayFactor: CGFloat = 0.82
    private let noiseFloor: CGFloat = 0.01

    private var targetAmplitude: CGFloat = 0
    private var isSpeaking = false

    // Synthetic animation state (used when real audio levels unavailable)
    private var syntheticPhase: CGFloat = 0
    private var syntheticTimer: Timer?

    // MARK: - Public API

    /// Feed a raw audio level sample (0.0 – 1.0) from WebRTC stats.
    func updateLevel(_ level: Float) {
        let clamped = CGFloat(max(0, min(1, level)))
        if clamped > noiseFloor {
            targetAmplitude = clamped
        }
    }

    /// Notify the analyzer whether the AI is currently speaking.
    /// When speaking with no real audio levels flowing, a synthetic
    /// mouth animation is generated automatically.
    func setSpeaking(_ speaking: Bool) {
        isSpeaking = speaking
        if speaking {
            startSyntheticAnimation()
        } else {
            stopSyntheticAnimation()
            targetAmplitude = 0
        }
    }

    /// Call once per frame (e.g. from a 30 fps timer) to advance smoothing.
    func tick() {
        // Exponential smoothing toward target
        let delta = targetAmplitude - amplitude
        amplitude += delta * smoothingFactor

        // Decay when idle
        if targetAmplitude < noiseFloor {
            amplitude *= decayFactor
            if amplitude < 0.005 { amplitude = 0 }
        }

        // Perceptual curve so small changes are more visible
        mouthOpenness = pow(amplitude, 0.65)
    }

    /// Resets all state.
    func stop() {
        stopSyntheticAnimation()
        targetAmplitude = 0
        amplitude = 0
        mouthOpenness = 0
    }

    // MARK: - Synthetic Animation

    private func startSyntheticAnimation() {
        guard syntheticTimer == nil else { return }
        syntheticTimer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isSpeaking else { return }
                self.syntheticPhase += CGFloat.random(in: 0.3...0.8)
                let base = 0.40 + 0.30 * sin(self.syntheticPhase)
                let noise = CGFloat.random(in: -0.15...0.15)
                self.targetAmplitude = max(0.08, min(1.0, base + noise))
            }
        }
    }

    private func stopSyntheticAnimation() {
        syntheticTimer?.invalidate()
        syntheticTimer = nil
        syntheticPhase = 0
    }
}
