import UIKit
import CoreHaptics

/// Haptic ticks for the garage: a crisp click per 15-degree ratchet turn, a heavier
/// double knock when a bolt reaches full torque, and a soft thud for light actions.
/// Falls back to `UIImpactFeedbackGenerator` on devices or simulators without haptics.
final class RatchetHaptics {
    static let shared = RatchetHaptics()

    private var engine: CHHapticEngine?
    private let supportsHaptics: Bool = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() {}

    /// Warms up the haptic engine. Safe to call at any time.
    func prepare() {
        guard supportsHaptics else { return }
        _ = ensureEngine()
    }

    /// One crisp ratchet click per 15-degree bolt turn.
    func click(intensity: Float = 0.65) {
        fire(intensity: intensity, sharpness: 0.75, duration: 0.035, fallback: .light)
    }

    /// Heavier double knock when a bolt reaches full torque.
    func fullTorque() {
        guard supportsHaptics, ensureEngine() != nil else {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            return
        }
        let first = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55)
        ], relativeTime: 0.0)
        let second = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.9),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4)
        ], relativeTime: 0.06)
        play([first, second], fallback: .heavy)
    }

    /// Soft thud for tool changes, picking parts and fluid pours.
    func thud() {
        fire(intensity: 0.4, sharpness: 0.25, duration: 0.05, fallback: .medium)
    }

    // MARK: - Engine plumbing

    private func ensureEngine() -> CHHapticEngine? {
        if let engine = engine { return engine }
        guard supportsHaptics else { return nil }
        do {
            let created = try CHHapticEngine()
            created.playsHapticsOnly = true
            created.stoppedHandler = { [weak self] _ in
                self?.engine = nil
            }
            created.resetHandler = { [weak self] in
                try? self?.engine?.start()
            }
            try created.start()
            engine = created
            return created
        } catch {
            engine = nil
            return nil
        }
    }

    private func fire(intensity: Float, sharpness: Float, duration: TimeInterval, fallback: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard supportsHaptics, ensureEngine() != nil else {
            UIImpactFeedbackGenerator(style: fallback).impactOccurred()
            return
        }
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: 0.0)
        play([event], fallback: fallback)
    }

    private func play(_ events: [CHHapticEvent], fallback: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard let engine = ensureEngine() else {
            UIImpactFeedbackGenerator(style: fallback).impactOccurred()
            return
        }
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            UIImpactFeedbackGenerator(style: fallback).impactOccurred()
        }
    }
}
