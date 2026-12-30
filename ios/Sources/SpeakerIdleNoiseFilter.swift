import Foundation
import LiveKit

/// Reduces the remote noise floor on speakerphone without hard-muting quiet speech.
final class SpeakerIdleNoiseFilter: NSObject, AudioCustomProcessingDelegate, @unchecked Sendable {
    // WebRTC serializes the processor's initialization, render callbacks and release.
    private static let idleGain: Float = 0.035
    // LiveKit's raw Float buffers use the Int16 sample scale. 52 is about -56 dBFS.
    private static let openPower: Float = 52 * 52
    private static let closePower: Float = 29 * 29

    private var sampleRate: Float = 48_000
    private var gain = SpeakerIdleNoiseFilter.idleGain
    private var holdFrames = 0
    private var attack: Float = 0
    private var release: Float = 0

    func audioProcessingInitialize(sampleRate: Int, channels: Int) {
        self.sampleRate = Float(max(1, sampleRate))
        attack = 1 - exp(-1 / (0.004 * self.sampleRate))
        release = 1 - exp(-1 / (0.055 * self.sampleRate))
        reset()
    }

    func audioProcessingProcess(audioBuffer: LKAudioBuffer) {
        let frames = audioBuffer.frames
        guard frames > 0, audioBuffer.channels > 0 else { return }

        var power: Float = 0
        for channel in 0..<audioBuffer.channels {
            let samples = audioBuffer.rawBuffer(forChannel: channel)
            var energy: Float = 0
            for index in 0..<frames { energy += samples[index] * samples[index] }
            power = max(power, energy / Float(frames))
        }

        let threshold = holdFrames > 0 ? Self.closePower : Self.openPower
        if power >= threshold { holdFrames = Int(sampleRate * 0.25) }
        let target: Float = holdFrames > 0 ? 1 : Self.idleGain
        holdFrames = max(0, holdFrames - frames)
        let step = target > gain ? attack : release
        let start = gain

        for channel in 0..<audioBuffer.channels {
            let samples = audioBuffer.rawBuffer(forChannel: channel)
            var next = start
            for index in 0..<frames {
                next += (target - next) * step
                samples[index] *= next
            }
            gain = next
        }
    }

    func audioProcessingRelease() { reset() }

    private func reset() {
        holdFrames = 0
        gain = Self.idleGain
    }
}
