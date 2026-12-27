import Foundation
import AVFoundation

/// Live parameters for the procedural engine sound. Written on the main thread,
/// read inside the audio render block.
final class EngineAudioState {
    var rpm: Double = 0.0
    var throttle: Double = 0.0
    var limiter: Bool = false
    var squeal: Double = 0.0
    var running: Bool = false

    private var firePhase: Double = 0.0
    private var subPhase: Double = 0.0
    private var squealPhase: Double = 0.0
    private var noiseSeed: UInt32 = 0x1234_5678
    private var smoothedRPM: Double = 850.0
    private var smoothedAmp: Double = 0.0
    private var smoothedSqueal: Double = 0.0
    private var smoothedNoise: Double = 0.0

    /// Produces the next mono sample. Called from the real-time audio thread only.
    func nextSample(sampleRate: Double) -> Float {
        let rpmTarget = max(rpm, 250.0)
        smoothedRPM += (rpmTarget - smoothedRPM) * 0.0020
        let ampTarget: Double = running ? (0.30 + 0.55 * min(max(throttle, 0.0), 1.0)) : 0.0
        smoothedAmp += (ampTarget - smoothedAmp) * 0.0030
        let squealTarget = min(max(squeal, 0.0), 1.0)
        smoothedSqueal += (squealTarget - smoothedSqueal) * 0.0040

        // Four-stroke four-cylinder: two firing pulses per crank revolution.
        let firingHz = smoothedRPM / 60.0 * 2.0
        firePhase += firingHz / sampleRate
        if firePhase >= 1.0 { firePhase -= 1.0 }
        subPhase += firingHz * 0.5 / sampleRate
        if subPhase >= 1.0 { subPhase -= 1.0 }

        // Noise source (deterministic LCG).
        noiseSeed = noiseSeed &* 1_664_525 &+ 1_013_904_223
        let noise = Double((noiseSeed >> 8) & 0xFFFF) / 32768.0 - 1.0
        smoothedNoise += (noise - smoothedNoise) * 0.25

        // Engine tone: filtered saw-ish pulse train plus a soft sub harmonic.
        let saw = 2.0 * firePhase - 1.0
        let pulse = exp(-firePhase * 5.0) - 0.35
        let sub = sin(2.0 * Double.pi * subPhase)
        let engineTone = (0.55 * saw + 0.45 * pulse + 0.35 * sub) * smoothedAmp
        let rumble = smoothedNoise * smoothedAmp * (0.10 + 0.25 * throttle)

        // Limiter bounce: chop the sound while the cut is active.
        let limiterGate = limiter ? 0.25 : 1.0

        // Tire squeal: a narrow band tone with noisy flutter.
        let squealHz = 1500.0 + 500.0 * smoothedSqueal
        squealPhase += squealHz / sampleRate
        if squealPhase >= 1.0 { squealPhase -= 1.0 }
        let squealTone = sin(2.0 * Double.pi * squealPhase) * smoothedSqueal * (0.20 + 0.10 * smoothedNoise)

        let mixed = (engineTone * limiterGate * 0.42) + rumble + squealTone
        let limited = max(-1.0, min(1.0, mixed))
        return Float(limited * 0.9)
    }
}

/// Generates the engine idle, rev, limiter and tire squeal sounds in real time.
/// The sound follows the telemetry values pushed through `update(...)`.
final class EngineAudioEngine {
    private let engine = AVAudioEngine()
    private let state = EngineAudioState()
    private var sourceNode: AVAudioSourceNode?
    private var isRunning = false
    private let sampleRate: Double = 44100.0

    /// Prepares the session and starts rendering. Safe to call repeatedly.
    func start() {
        guard !isRunning else { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }

        let audioState = state
        let rate = sampleRate
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = audioState.nextSample(sampleRate: rate)
                for buffer in buffers {
                    guard let data = buffer.mData else { continue }
                    let pointer = data.assumingMemoryBound(to: Float.self)
                    if frame < Int(buffer.mDataByteSize) / MemoryLayout<Float>.size {
                        pointer[frame] = sample
                    }
                }
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.75

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            try engine.start()
            sourceNode = node
            isRunning = true
        } catch {
            engine.detach(node)
            sourceNode = nil
            isRunning = false
            state.running = false
        }
    }

    func stop() {
        state.running = false
        state.throttle = 0.0
        state.squeal = 0.0
        state.limiter = false
        guard isRunning else { return }
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
        }
        sourceNode = nil
        isRunning = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Pushes the current telemetry values into the synthesizer.
    func update(rpm: Double, throttle: Double, limiter: Bool, squeal: Double, running: Bool) {
        state.rpm = rpm
        state.throttle = throttle
        state.limiter = limiter
        state.squeal = squeal
        state.running = running
    }
}
